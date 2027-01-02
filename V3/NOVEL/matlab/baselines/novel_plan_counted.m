function [uavs, tasks, planLog] = novel_plan_counted(uavs, tasks, U, t, cfg, opts)
% NOVEL_PLAN_COUNTED  Copy of novel_plan.m (frozen at ef72cad) that also reports work.
%   The planning logic is unchanged; the only additions are the work counters and
%   one optional stop rule used by the plain-LNS baseline:
%   planLog.work.greedy  queue evaluations inside the greedy start (greedy_plan_counted)
%   planLog.work.drop    queue evaluations of the ejection step (and the start evaluation)
%   planLog.work.lns     queue evaluations of the ruin-and-recreate step
%   planLog.work.total   sum of the three
%   opts.totalWorkLimit  if > 0, the LNS also stops once total work reaches this limit
%                        (checked before each LNS iteration, like the LNS budget).
% NOVEL_PLAN  Centralised replanner: greedy start + regret insertion + dropping +
%   scarce-payload protection + ruin-and-recreate search.
%   [uavs, tasks, planLog] = novel_plan(uavs, tasks, U, t, cfg)
%   [uavs, tasks, planLog] = novel_plan(uavs, tasks, U, t, cfg, opts)
%   Same call shape as greedy_plan(uavs, tasks, U, t, cfg, wholeFleet):
%   U = tasks without a UAV (lost their payload, or did not fit earlier).
%   opts = novel_params overrides (struct) or a full parameter struct.
%
%   Steps (each can be switched off in novel_params):
%   0. Start from the whole-fleet greedy plan (greedy_plan, unchanged).
%   1. Exhaustive remove-one-and-reinsert (ejection move): take one planned
%      waiting task out, refill with regret insertion, keep the change only if
%      more tasks are on time. Repeat until no single removal helps.
%   2. Ruin-and-recreate: remove k planned tasks (random / related / worst),
%      re-insert with regret insertion, accept only if the plan improves
%      (more on-time tasks; ties: more total slack), until the time budget.
%   Scarce-payload protection adds a cost for giving a task to a UAV whose
%   payloads are in higher demand than necessary for that task.
%
%   Feasibility and timing use exactly greedy_plan's model: travel and execution
%   rounded up to the 1 s tick, a task is on time if it finishes by
%   ceil(deadline) - dt, the task being executed is locked, overload slowdown is
%   not predicted. A plan is "valid" if every planned waiting task is on time and
%   on a capable UAV. The objective counts planned on-time tasks.
%   The returned plan is never worse than the greedy start on that objective.

tStart = tic;
workUnits = 0;   % deterministic work counter (queue evaluations)
if nargin < 6 || isempty(opts), opts = struct(); end
P = novel_params(opts);

dt = cfg.sim.dt;
nU = numel(uavs);
nT = numel(tasks);
loc = vertcat(tasks.location);
execT = ceil([tasks.execTime] / dt) * dt;
lastOk = ceil([tasks.deadline] / dt) * dt - dt;   % last tick at which a finish counts
speed = [uavs.speed];
u0 = [tasks.assignedUAV];

if isfield(cfg, 'bdtr') && isfield(cfg.bdtr, 'nominalCapacity') && ~isempty(cfg.bdtr.nominalCapacity)
    nomCap = cfg.bdtr.nominalCapacity;
else
    nomCap = Inf;
end

% ---- Start point of each queue: after the task being executed, or now ----
% (identical to greedy_plan)
locked = zeros(1, nU); t0 = t * ones(1, nU); pos = vertcat(uavs.position);
lockList = zeros(1, 0);
for i = 1:nU
    q = reshape(uavs(i).queue, 1, []);
    a = uavs(i).assignedTask;
    if a > 0 && ~isempty(q) && q(1) == a && isfield(tasks, 'onStationUAV') && ...
            ~isempty(tasks(a).onStationUAV) && tasks(a).onStationUAV == i && ~isnan(tasks(a).arrivalTime)
        locked(i) = a;
        lockList(end+1) = a; %#ok<AGROW>
        t0(i) = max(t, tasks(a).arrivalTime + execT(a));
        pos(i, :) = tasks(a).location;
    end
end

% ---- Capability matrix: compat(k, i) = UAV i can do task k now ----
compat = false(nT, nU);
for i = 1:nU
    for k = 1:nT
        compat(k, i) = all(ismember(tasks(k).requiredCap, uavs(i).capabilities));
    end
end

% ---- Scarcity of each UAV's remaining payloads ----
scar = zeros(1, nU);
if P.useScarcity
    scar = scarcityPerUAV();
end

% ======================= 0. Greedy start =======================
if P.startFromGreedy
    [uavs, tasks, gLog] = greedy_plan_counted(uavs, tasks, U, t, cfg, true);
    greedyWork = gLog.workUnits;
end
if ~exist('greedyWork', 'var'), greedyWork = 0; end
workAfterStart = workUnits;
Qg = cell(1, nU);
for i = 1:nU
    q = reshape(uavs(i).queue, 1, []);
    if locked(i) > 0 && ~isempty(q) && q(1) == locked(i), q(1) = []; end
    Qg{i} = q;
end
[ng, sg, validG] = evaluate(Qg);

Q = Qg; nCur = ng; sCur = sg;
stats = struct('regretAdded', 0, 'dropped', 0, 'relocated', 0, 'lnsIter', 0, 'lnsAccepted', 0);


% ======================= 1. Exhaustive remove-one-and-reinsert =======================
if P.useDrop
    workDrop0 = workUnits;
    dropCut = false;
    for pass = 1:P.dropMaxPasses
        pool = candidatePool(Q);
        if isempty(pool), break; end
        planned = [Q{:}];
        planned = orderDropCandidates(Q, planned);
        bestGain = 0; bestQ = {}; bestS = -Inf;
        for d = planned
            if dropBudgetSpent(workDrop0), dropCut = true; break; end
            Qd = removeTasks(Q, d);
            [Qd, ~] = regretInsert(Qd, [pool, d]);
            [nd, sd, vd] = evaluate(Qd);
            if vd && nd > nCur && (nd - nCur > bestGain || (nd - nCur == bestGain && sd > bestS))
                bestGain = nd - nCur; bestQ = Qd; bestS = sd;
            end
        end
        if bestGain <= 0, break; end
        before = [Q{:}]; after = [bestQ{:}];
        gone = setdiff(before, after);          % left their old queue
        stats.dropped = stats.dropped + numel(setdiff(before, after));
        stats.relocated = stats.relocated + numel(intersect(gone, [bestQ{:}]));
        Q = bestQ; nCur = nCur + bestGain; sCur = bestS;
        if dropCut, break; end
    end
end

workAfterDrop = workUnits;

% ======================= 3. Ruin-and-recreate =======================
if P.useLNS && P.timeBudgetMs > 0
    % Private deterministic generator (Octave has no RandStream). The global RNG
    % is saved and restored, so the simulator's own random state is untouched.
    savedRng = rng();
    restoreRng = onCleanup(@() rng(savedRng));
    rng(planSeed(), 'twister');
    ops = P.lnsOperators;
    tLns = tic;
    work0 = workUnits;
    while stats.lnsIter < P.lnsMaxIter && lnsBudgetLeft(tLns, work0)
        stats.lnsIter = stats.lnsIter + 1;
        planned = [Q{:}];
        if isempty(planned), break; end
        k = P.lnsRemoveMin + floor(rand() * (P.lnsRemoveMax - P.lnsRemoveMin + 1));
        k = min(k, numel(planned));
        op = ops{1 + floor(rand() * numel(ops))};
        R = selectRemoval(Q, planned, k, op);
        Qr = removeTasks(Q, R);
        [Qr, ~] = regretInsert(Qr, candidatePool(Qr));   % the pool already contains the removed tasks R
        [nr, sr, vr] = evaluate(Qr);
        if vr && better(nr, sr, nCur, sCur)
            Q = Qr; nCur = nr; sCur = sr;
            stats.lnsAccepted = stats.lnsAccepted + 1;
        end
    end
end

% Never return something worse than the greedy start.
if nCur < ng
    Q = Qg;
end

% ======================= Write back =======================
owner = zeros(1, nT);
for i = 1:nU
    owner(Q{i}) = i;
end
% Every released, unfinished task that is not being executed: greedy_plan may
% have dropped queued tasks that were not in U, and those can be re-inserted here.
stW = {tasks.status};
plannedAll = find(~strcmp(stW, 'complete') & ~strcmp(stW, 'failed') & ~strcmp(stW, 'pending') & ...
    [tasks.releaseTime] <= t);
plannedAll = union(plannedAll, union(U(:)', [Qg{:}]));
plannedAll = setdiff(plannedAll, lockList);
for k = plannedAll
    i = owner(k);
    if i > 0
        tasks(k).assignedUAV = i;
        tasks(k).status = 'assigned';
        tasks(k).atriskReason = '';
    else
        tasks(k).assignedUAV = 0;
        tasks(k).status = 'unassigned';
    end
    tasks(k).arrivalTime = NaN;
    if isfield(tasks, 'onStationUAV'), tasks(k).onStationUAV = 0; end
end
for i = 1:nU
    qi = Q{i};
    if locked(i) > 0, qi = [locked(i), qi]; end
    uavs(i).queue = qi;
    if isempty(uavs(i).queue), uavs(i).assignedTask = 0; else, uavs(i).assignedTask = uavs(i).queue(1); end
end

u1 = [tasks.assignedUAV];
dropped = plannedAll(u1(plannedAll) == 0 & u0(plannedAll) > 0);
planLog.elapsed_ms = toc(tStart) * 1000;
planLog.screened = struct('taskIdx', num2cell(dropped), 'fromUAV', num2cell(u0(dropped)));
planLog.screened_count = numel(dropped);
planLog.displaced_count = 0;
planLog.novel = stats;
planLog.novel.greedyOnTime = ng;
planLog.novel.finalOnTime = nCur;
planLog.work = struct('greedy', greedyWork, 'startEval', workAfterStart, ...
    'drop', workAfterDrop - workAfterStart, 'lns', workUnits - workAfterDrop, ...
    'total', greedyWork + workUnits);

%% ======================= helpers =======================


    function tf = lnsBudgetLeft(tLns, work0)
        if isfield(P, 'totalWorkLimit') && P.totalWorkLimit > 0 && (greedyWork + workUnits) >= P.totalWorkLimit
            tf = false; return;
        end
        if strcmp(P.budgetMode, 'work')
            tf = (workUnits - work0) < P.timeBudgetMs * P.workPerMs;
        else
            tf = toc(tLns) * 1000 < P.timeBudgetMs;
        end
    end


    function tf = dropBudgetSpent(workDrop0)
        tf = P.dropBudgetMs > 0 && (workUnits - workDrop0) >= P.dropBudgetMs * P.workPerMs;
    end


    function ord = orderDropCandidates(Qx, planned)
        % Try the most promising removals first, so a drop budget cuts the least useful ones.
        ord = planned;
        if isempty(planned) || strcmp(P.dropOrder, 'queue'), return; end
        key = zeros(1, numel(planned));
        idxOf = zeros(1, nT); uavOf = zeros(1, nT);
        slack = zeros(1, nT);
        for ii = 1:nU
            q = Qx{ii};
            if isempty(q), continue; end
            C = finishTimes(q, ii);
            slack(q) = lastOk(q) - C;
            idxOf(q) = 1:numel(q); uavOf(q) = ii;
        end
        for jj = 1:numel(planned)
            d = planned(jj);
            switch P.dropOrder
                case 'slack'      % most slack first: cheap to lose, frees time
                    key(jj) = -slack(d);
                case 'long'       % longest execution first (Moore-Hodgson drops the longest)
                    key(jj) = -execT(d);
                case 'late'       % latest deadline first
                    key(jj) = -lastOk(d);
                otherwise
                    key(jj) = jj;
            end
        end
        [~, o] = sortrows([key(:), planned(:)]);
        ord = planned(o);
    end

    function C = finishTimes(q, i)
        % Finish time of each task in waiting queue q of UAV i (greedy_plan's model).
        workUnits = workUnits + 1;
        if isempty(q), C = zeros(1, 0); return; end
        pts = [pos(i, :); loc(q, :)];
        legs = ceil(sqrt(sum(diff(pts, 1, 1).^2, 2))' / (speed(i) * dt)) * dt;
        if locked(i) == 0, legs(1) = max(0, legs(1) - dt); end   % moves in this tick
        C = t0(i) + cumsum(legs + execT(q));
    end

    function [n, s, valid] = evaluate(Qx)
        n = 0; s = 0; valid = true;
        for ii = 1:nU
            q = Qx{ii};
            if isempty(q), continue; end
            C = finishTimes(q, ii);
            on = C <= lastOk(q);
            n = n + sum(on);
            s = s + sum(lastOk(q(on)) - C(on));
            if ~all(on) || ~all(compat(q, ii)), valid = false; end
            if strcmp(P.capacityMode, 'hard') && numel(q) + (locked(ii) > 0) > max(nomCap, numel(Qg{ii}) + (locked(ii) > 0))
                valid = false;
            end
        end
    end

    function tf = better(n1, s1, n2, s2)
        if P.slackTieBreak
            tf = n1 > n2 || (n1 == n2 && s1 > s2 + 1e-9);
        else
            tf = n1 > n2;   % keep the current (greedy-like) plan unless more tasks are on time
        end
    end

    function pool = candidatePool(Qx)
        % Released, unfinished, not expired, not locked, not queued, with some capable UAV.
        inQ = [[Qx{:}], lockList];
        st = {tasks.status};
        ok = ~strcmp(st, 'complete') & ~strcmp(st, 'failed') & ~strcmp(st, 'pending') & ...
            [tasks.releaseTime] <= t & [tasks.deadline] > t;
        pool = setdiff(find(ok), inQ);
        pool = pool(any(compat(pool, :), 2))';
        pool = reshape(pool, 1, []);
    end

    function Qx = removeTasks(Qx, R)
        for ii = 1:nU
            Qx{ii} = Qx{ii}(~ismember(Qx{ii}, R));
        end
    end

    function [Qx, pool] = regretInsert(Qx, pool)
        pool = reshape(pool, 1, []);
        while ~isempty(pool)
            bestRegret = -Inf; bestTask = 0; bestI = 0; bestP = 0; bestKey = Inf;
            for kk = pool
                [costs, us, ps] = insertionOptions(Qx, kk);
                if isempty(costs), continue; end
                [cs, ord] = sort(costs);
                if numel(cs) >= P.regretK
                    regret = cs(P.regretK) - cs(1);
                else
                    regret = 1e6 + (P.regretK - numel(cs)) * 1e3 - cs(1);  % fewer options first
                end
                if regret > bestRegret + 1e-9 || (abs(regret - bestRegret) <= 1e-9 && cs(1) < bestKey)
                    bestRegret = regret; bestTask = kk; bestI = us(ord(1)); bestP = ps(ord(1)); bestKey = cs(1);
                end
            end
            if bestTask == 0, break; end
            q = Qx{bestI};
            Qx{bestI} = [q(1:bestP-1), bestTask, q(bestP:end)];
            pool(pool == bestTask) = [];
        end
    end

    function [costs, us, ps] = insertionOptions(Qx, kk)
        % Best feasible position in each capable UAV, with its cost.
        costs = zeros(1, 0); us = zeros(1, 0); ps = zeros(1, 0);
        for ii = find(compat(kk, :))
            q = Qx{ii};
            n = numel(q);
            C0 = finishTimes(q, ii);
            onTime = C0 <= lastOk(q);
            endOld = max([t0(ii), C0]);
            len = n + (locked(ii) > 0);
            if strcmp(P.capacityMode, 'hard') && len + 1 > max(nomCap, numel(Qg{ii}) + (locked(ii) > 0))
                continue;
            end
            pen = 0;
            if P.useScarcity
                others = compat(kk, :); others(ii) = false;
                if any(others)
                    pen = P.scarcityWeight * max(0, scar(ii) - min(scar(others)));
                end
            end
            if strcmp(P.capacityMode, 'soft') && len + 1 > nomCap
                pen = pen + P.capacityPenalty * (len + 1 - nomCap);
            end
            bCost = Inf; bPos = 0; bFin = Inf;
            for p = 1:n + 1
                qNew = [q(1:p-1), kk, q(p:end)];
                C = finishTimes(qNew, ii);
                if C(p) > lastOk(kk) || any(onTime(p:end) & C(p+1:end) > lastOk(q(p:end))), continue; end
                added = C(end) - endOld;
                if added < bCost - 1e-9 || (abs(added - bCost) <= 1e-9 && C(p) < bFin)
                    bCost = added; bPos = p; bFin = C(p);
                end
            end
            if bPos > 0
                costs(end+1) = bCost + pen; us(end+1) = ii; ps(end+1) = bPos; %#ok<AGROW>
            end
        end
    end

    function R = selectRemoval(Qx, planned, k, op)
        switch op
            case 'random'
                R = planned(randperm(numel(planned), k));
            case 'worst'
                slack = zeros(1, nT);
                for ii = 1:nU
                    q = Qx{ii};
                    if isempty(q), continue; end
                    C = finishTimes(q, ii);
                    slack(q) = lastOk(q) - C;
                end
                [~, ord] = sort(slack(planned), 'ascend');
                % rank-biased: pick among the worst with decreasing probability
                cand = planned(ord);
                R = zeros(1, 0);
                while numel(R) < k && ~isempty(cand)
                    idx = ceil(numel(cand) * rand()^3);
                    R(end+1) = cand(idx); %#ok<AGROW>
                    cand(idx) = [];
                end
            otherwise  % 'related'
                seed = planned(ceil(numel(planned) * rand()));
                rest = planned(planned ~= seed);
                rel = zeros(1, numel(rest));
                for jj = 1:numel(rest)
                    kk = rest(jj);
                    travel = ceil(norm(loc(kk, :) - loc(seed, :)) / (speed(1) * dt)) * dt;
                    same = isequal(tasks(kk).requiredCap, tasks(seed).requiredCap);
                    rel(jj) = P.relatedDistW * travel + P.relatedDeadW * abs(tasks(kk).deadline - tasks(seed).deadline) ...
                        - P.relatedCapBonus * same;
                end
                [~, ord] = sort(rel, 'ascend');
                R = [seed, rest(ord(1:k-1))];
        end
    end

    function s = planSeed()
        if ~isempty(P.seed)
            base = P.seed;
        elseif isfield(cfg, 'novelSeed') && ~isempty(cfg.novelSeed)
            base = cfg.novelSeed;
        else
            base = 12345;
        end
        s = mod(double(base) * 1000 + round(t), 2^32 - 1);
    end

    function scar = scarcityPerUAV()
        types = {};
        for k = 1:nT
            rc = tasks(k).requiredCap;
            if ischar(rc), rc = {rc}; end
            for c = 1:numel(rc)
                if ~any(strcmp(types, rc{c})), types{end+1} = rc{c}; end %#ok<AGROW>
            end
        end
        nC = numel(types);
        slots = zeros(1, nC); demand = zeros(1, nC);
        st = {tasks.status};
        pend = ~strcmp(st, 'complete') & ~strcmp(st, 'failed') & [tasks.releaseTime] <= t & [tasks.deadline] > t;
        for c = 1:nC
            for ii = 1:nU
                slots(c) = slots(c) + any(strcmp(uavs(ii).capabilities, types{c}));
            end
            for k = find(pend)
                rc = tasks(k).requiredCap;
                if ischar(rc), rc = {rc}; end
                demand(c) = demand(c) + any(strcmp(rc, types{c}));
            end
        end
        ratio = demand ./ max(slots, 1);
        scar = zeros(1, nU);
        for ii = 1:nU
            has = false(1, nC);
            for c = 1:nC, has(c) = any(strcmp(uavs(ii).capabilities, types{c})); end
            if any(has), scar(ii) = sum(ratio(has)) / sum(has); end
        end
    end
end
