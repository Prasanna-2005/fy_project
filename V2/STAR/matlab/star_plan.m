function [uavs, tasks, U_out, planLog] = star_plan(uavs, tasks, U_in, affectedUAVs, t, cfg, opts, D_dist)
% STAR_PLAN  Main STAR planner: Step 0 Screening, Phase A Insertion,
%            Phase B Cascading Relocation, Phase C Lexicographic Refinement.
%
%   [uavs, tasks, U_out, planLog] = star_plan(uavs, tasks, U_in, affectedUAVs, t, cfg, opts, D_dist)
%
%   Aligned to move_fleet_step.m discrete-tick physics (dt = cfg.sim.dt).
%   U_in:    unassigned task indices
%   U_out:   tasks still unassigned after planning
%   planLog: struct with timing and diagnostics

tPlanStart = tic;

[delta, nomCap] = overload_params(cfg);
dt = 1;
if isfield(cfg, 'sim') && isfield(cfg.sim, 'dt') && ~isempty(cfg.sim.dt)
    dt = cfg.sim.dt;
end

N_U = numel(uavs);
N_K = numel(tasks);
tEnd = cfg.sim.tEnd;
v_all = [uavs.speed];

% ---- Build task data arrays for fast access ----
taskLocs      = vertcat(tasks.location);
taskExec      = [tasks.execTime]';
rawDeadlines  = [tasks.deadline]';
if dt > 0
    taskDeadlines = ceil(rawDeadlines / dt) * dt - dt;
    taskDeadlines(isinf(rawDeadlines)) = Inf;
else
    taskDeadlines = rawDeadlines;
end
taskPriority  = [tasks.priority]';

% ---- Discrete execution durations ----
if dt > 0
    tauNom = ceil(taskExec / dt) * dt;
    if delta > 0 && delta < 1
        tauStr = ceil((taskExec / delta) / dt) * dt;
    else
        tauStr = tauNom;
    end
else
    tauNom = taskExec;
    if delta > 0 && delta < 1
        tauStr = taskExec / delta;
    else
        tauStr = tauNom;
    end
end
deltaExec = tauStr - tauNom;

% Ablation A1: thresholdBlind forces s_j = 1, s_k = 1, delta_c = 0, relief = 0 everywhere in planner
if opts.thresholdBlind
    tauStr    = tauNom;
    deltaExec = zeros(size(tauNom));
end

% ---- Precompute pairwise task discrete travel-time matrix D_tt ----
if nargin < 8 || isempty(D_dist)
    dx_all = taskLocs(:, 1) - taskLocs(:, 1)';
    dy_all = taskLocs(:, 2) - taskLocs(:, 2)';
    dz_all = taskLocs(:, 3) - taskLocs(:, 3)';
    D_dist = sqrt(dx_all.^2 + dy_all.^2 + dz_all.^2);
end

uniformSpeed = all(v_all == v_all(1));
D_tt_uav = cell(1, N_U);
if uniformSpeed
    if dt > 0
        D_tt_shared = ceil(D_dist / (v_all(1) * dt)) * dt;
    else
        D_tt_shared = D_dist / v_all(1);
    end
    for i = 1:N_U
        D_tt_uav{i} = D_tt_shared;
    end
else
    for i = 1:N_U
        if dt > 0
            D_tt_uav{i} = ceil(D_dist / (v_all(i) * dt)) * dt;
        else
            D_tt_uav{i} = D_dist / v_all(i);
        end
    end
end

% ---- Build capability matrices ----
allCaps = {};
for i = 1:N_U
    allCaps = union(allCaps, uavs(i).capabilities);
end
for k = 1:N_K
    allCaps = union(allCaps, tasks(k).requiredCap);
end
nPayloads = numel(allCaps);

capMatrix = false(N_U, nPayloads);
for i = 1:N_U
    capMatrix(i, :) = ismember(allCaps, uavs(i).capabilities);
end

reqMatrix = false(N_K, nPayloads);
for k = 1:N_K
    reqMatrix(k, :) = ismember(allCaps, tasks(k).requiredCap);
end

% ---- Capability feasibility matrix: canDo(k,i) ----
canDo = false(N_K, N_U);
for i = 1:N_U
    missing = ~capMatrix(i, :);
    if ~any(missing)
        canDo(:, i) = true;
    else
        canDo(:, i) = ~any(reqMatrix(:, missing), 2);
    end
end

% ---- Record u0(k) and remaining mask ----
u0 = zeros(1, N_K);
remMask = false(1, N_K);
for k = 1:N_K
    if ~strcmp(tasks(k).status, 'complete') && ~strcmp(tasks(k).status, 'failed')
        u0(k) = tasks(k).assignedUAV;
        remMask(k) = true;
    end
end

% ---- Set lambda_m_eff ----
lambda_m_eff = opts.lambda_m;
if t == 0 && all(u0 == 0)
    lambda_m_eff = 0;
end

% ---- Extract queue state for each UAV ----
locked   = zeros(1, N_U);
Qs       = cell(1, N_U);
t0_arr   = zeros(1, N_U);
pos0_arr = zeros(N_U, 3);
hasOnStation = isfield(tasks, 'onStationUAV');

for i = 1:N_U
    aTask = uavs(i).assignedTask;
    fullQ = uavs(i).queue;

    if aTask > 0 && ~isempty(fullQ) && fullQ(1) == aTask && hasOnStation && ...
            ~isempty(tasks(aTask).onStationUAV) && tasks(aTask).onStationUAV == i && ...
            ~isnan(tasks(aTask).arrivalTime)
        locked(i) = aTask;
        Qs{i} = reshape(fullQ(2:end), 1, []);
        if opts.thresholdBlind
            effectiveExec = tasks(aTask).execTime;
        else
            effectiveExec = stretched_exec(tasks(aTask).execTime, numel(fullQ), delta, nomCap);
        end
        if dt > 0
            t0_arr(i) = max(t, tasks(aTask).arrivalTime + ceil(effectiveExec / dt) * dt);
        else
            remaining = max(0, effectiveExec - (t - tasks(aTask).arrivalTime));
            t0_arr(i) = t + remaining;
        end
        pos0_arr(i, :) = tasks(aTask).location;
    else
        locked(i) = 0;
        Qs{i} = reshape(fullQ, 1, []);
        t0_arr(i) = t;
        pos0_arr(i, :) = uavs(i).position;
    end
end

% ---- Precompute discrete anchor-to-task travel-time matrix D_anc (N_U x N_K) ----
D_anc = zeros(N_U, N_K);
for i = 1:N_U
    diffLoc = taskLocs - pos0_arr(i, :);
    d_vec = sqrt(sum(diffLoc.^2, 2))';
    if dt > 0
        if locked(i) > 0
            D_anc(i, :) = ceil(d_vec / (v_all(i) * dt)) * dt;
        else
            D_anc(i, :) = max(0, ceil(d_vec / (v_all(i) * dt)) - 1) * dt;
        end
    else
        D_anc(i, :) = d_vec / v_all(i);
    end
end

U = reshape(U_in, 1, []);
screenedCount = 0;
displacedCount = 0;
screenedList = struct('taskIdx', {}, 'fromUAV', {});

% ================================================================
% STEP 0: SCREENING
% ================================================================
if strcmp(opts.screenScope, 'all')
    scope = 1:N_U;
else
    scope = reshape(affectedUAVs, 1, []);
end

for si = 1:numel(scope)
    i = scope(si);
    [Q_new, U_scr] = screenFast(Qs{i}, locked(i), t0_arr(i), D_anc(i, :), D_tt_uav{i}, ...
        tauNom, tauStr, deltaExec, taskDeadlines, nomCap);
    if ~isempty(U_scr)
        Qs{i} = reshape(Q_new, 1, []);
        U = reshape(union(U, U_scr, 'stable'), 1, []);
        screenedCount = screenedCount + numel(U_scr);
        for usi = 1:numel(U_scr)
            sk = U_scr(usi);
            screenedList(end+1) = struct('taskIdx', sk, 'fromUAV', i); %#ok<AGROW>
            tasks(sk).assignedUAV = 0;
            tasks(sk).status = 'unassigned';
            tasks(sk).arrivalTime = NaN;
            if hasOnStation
                tasks(sk).onStationUAV = 0;
            end
        end
    end
end
U = reshape(sort(unique(U)), 1, []);

% REFRESH all UAVs
infos = cell(1, N_U);
for i = 1:N_U
    infos{i} = refreshFast(Qs{i}, locked(i), t0_arr(i), D_anc(i, :), D_tt_uav{i}, ...
        tauNom, tauStr, deltaExec, taskDeadlines, nomCap);
end

% Compute scarcity using anchor times t0_arr
SP = computeScarcityFast(remMask, taskExec, capMatrix, reqMatrix, t0_arr, tEnd, nPayloads, opts.theta_max);

% ================================================================
% PHASE A: Column-Cached Opportunity-Cost Insertion
% ================================================================
best_p = zeros(N_K, N_U);
best_c = inf(N_K, N_U);
best_m = -inf(N_K, N_U);

for ui = 1:numel(U)
    k = U(ui);
    for i = 1:N_U
        if ~canDo(k, i); continue; end
        computeColumnEntry(k, i);
    end
end

while ~isempty(U)
    if opts.useOppCost
        bestTier = -1;
        bestKey  = -Inf;
        bestK    = Inf;
        bestI    = Inf;
        bestP    = Inf;

        for ui = 1:numel(U)
            k = U(ui);
            c1 = Inf; c2 = Inf;
            i1 = Inf; m1 = -Inf; p1 = Inf;
            nFeas = 0;

            for i = 1:N_U
                cst = best_c(k, i);
                if cst < Inf
                    nFeas = nFeas + 1;
                    if cst < c1
                        c2 = c1;
                        c1 = cst;
                        i1 = i;
                        m1 = best_m(k, i);
                        p1 = best_p(k, i);
                    elseif cst < c2
                        c2 = cst;
                    end
                end
            end

            if nFeas == 0; continue; end

            if nFeas == 1
                tier = 1;
                key = taskPriority(k) * opts.nu / (m1 + opts.tau_bar);
            else
                tier = 0;
                key = taskPriority(k) * ((c2 - c1) + opts.nu / (m1 + opts.tau_bar));
            end

            isBetter = (tier > bestTier) || ...
                       (tier == bestTier && key > bestKey) || ...
                       (tier == bestTier && key == bestKey && ...
                        (k < bestK || (k == bestK && (i1 < bestI || (i1 == bestI && p1 < bestP)))));
            if isBetter
                bestTier = tier;
                bestKey  = key;
                bestK    = k;
                bestI    = i1;
                bestP    = p1;
            end
        end
        if bestK == Inf; break; end
    else
        bestCost = Inf;
        bestK = 0;
        bestI = 0;
        for ui = 1:numel(U)
            k = U(ui);
            for i = 1:N_U
                cst = best_c(k, i);
                if cst < bestCost || (cst == bestCost && (k < bestK || (k == bestK && i < bestI)))
                    bestCost = cst;
                    bestK = k;
                    bestI = i;
                end
            end
        end
        if bestK == 0; break; end
    end

    k_star = bestK;
    i_star = bestI;
    p_star = best_p(k_star, i_star);

    Q_i = Qs{i_star};
    Qs{i_star} = [Q_i(1:p_star-1), k_star, Q_i(p_star:end)];
    tasks(k_star).assignedUAV = i_star;
    tasks(k_star).status = 'assigned';

    infos{i_star} = refreshFast(Qs{i_star}, locked(i_star), t0_arr(i_star), D_anc(i_star, :), ...
        D_tt_uav{i_star}, tauNom, tauStr, deltaExec, taskDeadlines, nomCap);

    U = reshape(U(U ~= k_star), 1, []);

    for ui = 1:numel(U)
        k = U(ui);
        if ~canDo(k, i_star); continue; end
        computeColumnEntry(k, i_star);
    end
end

% ================================================================
% PHASE B: Two-Pass Cascading Relocation Chains
% ================================================================
if opts.D_max > 0 && ~isempty(U)
    if numel(U) > 1
        urgency = taskDeadlines(U)' - t - tauNom(U)';
        prio = taskPriority(U)';
        sortMat = [-prio(:), urgency(:), U(:)];
        [~, sIdx] = sortrows(sortMat);
        U = reshape(U(sIdx), 1, []);
    end

    % Pass 1: allowDisp = false
    rescued = false(size(U));
    for ui = 1:numel(U)
        k = U(ui);
        [ok, ~] = relocateChain(k, taskPriority(k), opts.D_max, k, false);
        if ok
            rescued(ui) = true;
        end
    end
    U = reshape(U(~rescued), 1, []);

    % Pass 2: allowDisp = true
    if opts.allowDisplace && ~isempty(U)
        U_disp = [];
        rescued2 = false(size(U));
        for ui = 1:numel(U)
            k = U(ui);
            [ok, v_disp] = relocateChain(k, taskPriority(k), opts.D_max, k, true);
            if ok
                rescued2(ui) = true;
                if v_disp > 0
                    U_disp(end+1) = v_disp; %#ok<AGROW>
                    displacedCount = displacedCount + 1;
                end
            end
        end
        U_rem = reshape(U(~rescued2), 1, []);
        U_disp = reshape(U_disp, 1, []);
        U = reshape(union(U_rem, U_disp, 'stable'), 1, []);
    end
end

% ================================================================
% PHASE C: Lexicographic Schedule Refinement (Incremental Pair Caching)
% ================================================================
refineTrace = struct('before', {}, 'after', {}, 'kind', {});
if opts.enableRefine && N_K > 0
    maxMoves = opts.m_max * N_K;
    mig_cnt = zeros(1, N_K);
    moves = 0;
    eps_tol = opts.eps_tol;
    traceRefineFlag = isfield(opts, 'traceRefine') && opts.traceRefine;

    emptyIntra = struct('valid', false, 'dL2', 0, 'dL3', 0, 'r', 0, 'p', 0, 'v', 0);
    bestIntra = repmat(emptyIntra, 1, N_U);
    for i = 1:N_U
        bestIntra(i) = computeBestIntraUAV(i);
    end

    emptyInter = struct('valid', false, 'dL2', 0, 'dL3', 0, 'r', 0, 'p', 0, 'v', 0);
    bestInter = repmat(emptyInter, N_U, N_U);
    for i = 1:N_U
        for j = 1:N_U
            if i == j; continue; end
            bestInter(i, j) = computeBestInterPair(i, j);
        end
    end

    while moves < maxMoves
        bestdL2 = 0;
        bestdL3 = 0;
        bestMoveType = '';
        bestMoveData = [];

        for i = 1:N_U
            cand = bestIntra(i);
            if cand.valid && (cand.dL2 < bestdL2 || (cand.dL2 == bestdL2 && cand.dL3 < bestdL3 - eps_tol))
                bestdL2 = cand.dL2;
                bestdL3 = cand.dL3;
                bestMoveType = 'intra';
                bestMoveData = struct('i', i, 'r', cand.r, 'p', cand.p, 'v', cand.v);
            end
        end

        for i = 1:N_U
            for j = 1:N_U
                if i == j; continue; end
                cand = bestInter(i, j);
                if cand.valid && (cand.dL2 < bestdL2 || (cand.dL2 == bestdL2 && cand.dL3 < bestdL3 - eps_tol))
                    bestdL2 = cand.dL2;
                    bestdL3 = cand.dL3;
                    bestMoveType = 'inter';
                    bestMoveData = struct('i', i, 'j', j, 'r', cand.r, 'p', cand.p, 'v', cand.v);
                end
            end
        end

        if isempty(bestMoveType) || ~(bestdL2 < 0 || (bestdL2 == 0 && bestdL3 < -eps_tol))
            break;
        end

        if traceRefineFlag
            lamBefore = computeLambda();
        end

        if strcmp(bestMoveType, 'intra')
            i = bestMoveData.i;
            r = bestMoveData.r;
            p = bestMoveData.p;
            Q_i = Qs{i};
            task_moved = Q_i(r);
            Q_i(r) = [];
            Qs{i} = [Q_i(1:p-1), task_moved, Q_i(p:end)];
            touchedUAVs = i;
        else
            i = bestMoveData.i;
            j = bestMoveData.j;
            p = bestMoveData.p;
            v_task = bestMoveData.v;

            Qs{i} = Qs{i}(Qs{i} ~= v_task);
            Q_j = Qs{j};
            Qs{j} = [Q_j(1:p-1), v_task, Q_j(p:end)];
            tasks(v_task).assignedUAV = j;
            mig_cnt(v_task) = mig_cnt(v_task) + 1;
            touchedUAVs = [i, j];
        end

        for tIdx = 1:numel(touchedUAVs)
            ti = touchedUAVs(tIdx);
            infos{ti} = refreshFast(Qs{ti}, locked(ti), t0_arr(ti), D_anc(ti, :), ...
                D_tt_uav{ti}, tauNom, tauStr, deltaExec, taskDeadlines, nomCap);
        end
        if traceRefineFlag
            lamAfter = computeLambda();
            refineTrace(end+1) = struct('before', lamBefore, 'after', lamAfter, 'kind', bestMoveType); %#ok<AGROW>
        end
        moves = moves + 1;

        if ~isempty(U)
            changed = true;
            while changed
                changed = false;
                bestW = -1;
                bestCostU = Inf;
                bestKU = 0;
                bestIU = 0;
                bestPU = 0;
                for ui = 1:numel(U)
                    k = U(ui);
                    for tIdx = 1:numel(touchedUAVs)
                        ti = touchedUAVs(tIdx);
                        if ~canDo(k, ti); continue; end
                        info_ti = infos{ti};
                        D_anc_ti = D_anc(ti, :);
                        D_tt_ti  = D_tt_uav{ti};
                        for pp = 1:(info_ti.n + 1)
                            [cst, ~, ~] = evalInsertFast(k, pp, info_ti, D_anc_ti, D_tt_ti, ...
                                tauNom, tauStr, deltaExec, taskDeadlines, opts, SP(k, ti), u0(k), ti, lambda_m_eff);
                            if cst < Inf
                                wk = taskPriority(k);
                                if wk > bestW || (wk == bestW && cst < bestCostU) || ...
                                        (wk == bestW && cst == bestCostU && k < bestKU)
                                    bestW = wk;
                                    bestCostU = cst;
                                    bestKU = k;
                                    bestIU = ti;
                                    bestPU = pp;
                                end
                            end
                        end
                    end
                end
                if bestKU > 0
                    if traceRefineFlag
                        lamBefore = computeLambda();
                    end
                    Q_u = Qs{bestIU};
                    Qs{bestIU} = [Q_u(1:bestPU-1), bestKU, Q_u(bestPU:end)];
                    tasks(bestKU).assignedUAV = bestIU;
                    tasks(bestKU).status = 'assigned';
                    infos{bestIU} = refreshFast(Qs{bestIU}, locked(bestIU), t0_arr(bestIU), D_anc(bestIU, :), ...
                        D_tt_uav{bestIU}, tauNom, tauStr, deltaExec, taskDeadlines, nomCap);
                    U = reshape(U(U ~= bestKU), 1, []);
                    if traceRefineFlag
                        lamAfter = computeLambda();
                        refineTrace(end+1) = struct('before', lamBefore, 'after', lamAfter, 'kind', 'deferred_recovery'); %#ok<AGROW>
                    end
                    changed = true;
                end
            end
        end

        isTouched = false(1, N_U);
        isTouched(touchedUAVs) = true;
        for u = touchedUAVs
            bestIntra(u) = computeBestIntraUAV(u);
        end
        for a = 1:N_U
            for b = 1:N_U
                if a == b; continue; end
                if isTouched(a) || isTouched(b)
                    bestInter(a, b) = computeBestInterPair(a, b);
                end
            end
        end
    end
end

% ================================================================
% FINALIZE: Write back queues to uavs struct
% ================================================================
for i = 1:N_U
    if locked(i) > 0
        uavs(i).queue = [locked(i), Qs{i}];
    else
        uavs(i).queue = Qs{i};
    end
    if ~isempty(uavs(i).queue)
        uavs(i).assignedTask = uavs(i).queue(1);
    else
        uavs(i).assignedTask = 0;
    end
end

U_out = U;
planLog.elapsed_ms = toc(tPlanStart) * 1000;
planLog.screened_count = screenedCount;
planLog.displaced_count = displacedCount;
planLog.unassigned_count = numel(U_out);
planLog.screened = screenedList;
planLog.refineTrace = refineTrace;

% ================================================================
% NESTED FUNCTIONS
% ================================================================

    function computeColumnEntry(k, i)
        info_i   = infos{i};
        D_anc_i  = D_anc(i, :);
        D_tt_i   = D_tt_uav{i};
        sp_ki    = SP(k, i);
        u0_k     = u0(k);
        bestCostKI = Inf;
        bestPosKI  = 0;
        bestMarKI  = -Inf;
        for pp = 1:(info_i.n + 1)
            [c_val, m_val, ~] = evalInsertFast(k, pp, info_i, D_anc_i, D_tt_i, ...
                tauNom, tauStr, deltaExec, taskDeadlines, opts, sp_ki, u0_k, i, lambda_m_eff);
            if c_val < bestCostKI || (c_val == bestCostKI && pp < bestPosKI)
                bestCostKI = c_val;
                bestPosKI  = pp;
                bestMarKI  = m_val;
            end
        end
        best_p(k, i) = bestPosKI;
        best_c(k, i) = bestCostKI;
        best_m(k, i) = bestMarKI;
    end

    function res = computeBestIntraUAV(i)
        res = struct('valid', false, 'dL2', 0, 'dL3', 0, 'r', 0, 'p', 0, 'v', 0);
        Q_i = Qs{i};
        n_i = numel(Q_i);
        if n_i < 2; return; end
        info_i  = infos{i};
        D_anc_i = D_anc(i, :);
        D_tt_i  = D_tt_uav{i};
        bL3 = 0;
        for r = 1:n_i
            pLo = max(1, r - opts.W);
            pHi = min(n_i, r + opts.W);
            for p = pLo:pHi
                if p == r; continue; end
                [feas, dT] = evalIntraFast(r, p, info_i, D_anc_i, D_tt_i, ...
                    tauNom, tauStr, taskDeadlines);
                if feas && dT < bL3
                    bL3 = dT;
                    res.dL2 = 0;
                    res.dL3 = dT;
                    res.r = r;
                    res.p = p;
                    res.v = Q_i(r);
                end
            end
        end
        res.valid = (res.r > 0) && (bL3 < -opts.eps_tol);
    end

    function res = computeBestInterPair(i, j)
        res = struct('valid', false, 'dL2', 0, 'dL3', 0, 'r', 0, 'p', 0, 'v', 0);
        Q_i = Qs{i};
        n_i = numel(Q_i);
        if n_i == 0; return; end
        info_i = infos{i};
        info_j = infos{j};
        n_j = info_j.n;
        c_j = info_j.c_i;
        dL2 = double(n_j + c_j >= nomCap) - double(n_i + info_i.c_i > nomCap);
        if dL2 > 0
            return;
        end

        D_anc_i = D_anc(i, :);
        D_tt_i  = D_tt_uav{i};
        D_anc_j = D_anc(j, :);
        D_tt_j  = D_tt_uav{j};

        bL2 = 0;
        bL3 = 0;
        for r = 1:n_i
            v_task = Q_i(r);
            if mig_cnt(v_task) >= opts.m_max || ~canDo(v_task, j)
                continue;
            end
            g_r = removalGainFast(r, info_i, D_anc_i, D_tt_i, deltaExec);

            bestCostJ = Inf;
            bestPosJ  = 0;
            bestBtotJ = Inf;
            sp_vj = SP(v_task, j);
            u0_v  = u0(v_task);
            for pp = 1:(n_j + 1)
                [cst, ~, bt] = evalInsertFast(v_task, pp, info_j, D_anc_j, D_tt_j, ...
                    tauNom, tauStr, deltaExec, taskDeadlines, opts, sp_vj, u0_v, j, lambda_m_eff);
                if cst < bestCostJ || (cst == bestCostJ && pp < bestPosJ)
                    bestCostJ = cst;
                    bestPosJ  = pp;
                    bestBtotJ = bt;
                end
            end
            if bestCostJ == Inf; continue; end

            dL3 = bestBtotJ - g_r + lambda_m_eff * (double(j ~= u0_v) - double(i ~= u0_v));
            if (dL2 < bL2) || (dL2 == bL2 && dL3 < bL3)
                bL2 = dL2;
                bL3 = dL3;
                res.dL2 = dL2;
                res.dL3 = dL3;
                res.r = r;
                res.p = bestPosJ;
                res.v = v_task;
            end
        end
        res.valid = (res.r > 0) && ((bL2 < 0) || (bL2 == 0 && bL3 < -opts.eps_tol));
    end

    function [ok, v_displaced] = relocateChain(k, w_root, depth, visited, allowDisp)
        ok = false;
        v_displaced = 0;

        for i = 1:N_U
            if ~canDo(k, i); continue; end

            Q_i_local = Qs{i};
            n_i_local = numel(Q_i_local);
            if n_i_local == 0; continue; end

            D_anc_i = D_anc(i, :);
            D_tt_i  = D_tt_uav{i};
            info_i  = infos{i};

            candTasks = zeros(1, n_i_local);
            candGains = zeros(1, n_i_local);
            cntCand = 0;
            for rr = 1:n_i_local
                vv = Q_i_local(rr);
                if any(visited == vv); continue; end
                cntCand = cntCand + 1;
                candTasks(cntCand) = vv;
                candGains(cntCand) = removalGainFast(rr, info_i, D_anc_i, D_tt_i, deltaExec);
            end
            if cntCand == 0; continue; end
            candTasks = candTasks(1:cntCand);
            candGains = candGains(1:cntCand);

            if allowDisp
                sortMat = [-candGains(:), taskPriority(candTasks(:)), candTasks(:)];
            else
                sortMat = [-candGains(:), candTasks(:)];
            end
            [~, sOrd] = sortrows(sortMat);
            candTasks = candTasks(sOrd);
            if numel(candTasks) > opts.B
                candTasks = candTasks(1:opts.B);
            end

            for ci = 1:numel(candTasks)
                vv = candTasks(ci);

                Q_snap_all = Qs;
                info_snap_all = infos;
                tasks_snap_assignedUAV = [tasks.assignedUAV];
                tasks_snap_status = {tasks.status};

                Qs{i} = Qs{i}(Qs{i} ~= vv);
                infos{i} = refreshFast(Qs{i}, locked(i), t0_arr(i), D_anc_i, D_tt_i, ...
                    tauNom, tauStr, deltaExec, taskDeadlines, nomCap);

                bestCK = Inf;
                bestPK = 0;
                info_i_mod = infos{i};
                sp_ki = SP(k, i);
                u0_k  = u0(k);
                for pp = 1:(info_i_mod.n + 1)
                    [cst, ~, ~] = evalInsertFast(k, pp, info_i_mod, D_anc_i, D_tt_i, ...
                        tauNom, tauStr, deltaExec, taskDeadlines, opts, sp_ki, u0_k, i, lambda_m_eff);
                    if cst < bestCK || (cst == bestCK && pp < bestPK)
                        bestCK = cst;
                        bestPK = pp;
                    end
                end

                if bestCK < Inf
                    Q_i2 = Qs{i};
                    Qs{i} = [Q_i2(1:bestPK-1), k, Q_i2(bestPK:end)];
                    tasks(k).assignedUAV = i;
                    tasks(k).status = 'assigned';
                    infos{i} = refreshFast(Qs{i}, locked(i), t0_arr(i), D_anc_i, D_tt_i, ...
                        tauNom, tauStr, deltaExec, taskDeadlines, nomCap);

                    % 1. Direct relocation of vv to best (j != i, p') minimizing EVAL
                    bestRelocCost = Inf;
                    bestRelocJ = 0;
                    bestRelocP = 0;
                    u0_v = u0(vv);
                    for j = 1:N_U
                        if j == i || ~canDo(vv, j); continue; end
                        info_j  = infos{j};
                        D_anc_j = D_anc(j, :);
                        D_tt_j  = D_tt_uav{j};
                        sp_vj   = SP(vv, j);
                        for pp = 1:(info_j.n + 1)
                            [cst, ~, ~] = evalInsertFast(vv, pp, info_j, D_anc_j, D_tt_j, ...
                                tauNom, tauStr, deltaExec, taskDeadlines, opts, sp_vj, u0_v, j, lambda_m_eff);
                            if cst < bestRelocCost || (cst == bestRelocCost && (j < bestRelocJ || (j == bestRelocJ && pp < bestRelocP)))
                                bestRelocCost = cst;
                                bestRelocJ = j;
                                bestRelocP = pp;
                            end
                        end
                    end

                    if bestRelocCost < Inf
                        Q_j = Qs{bestRelocJ};
                        Qs{bestRelocJ} = [Q_j(1:bestRelocP-1), vv, Q_j(bestRelocP:end)];
                        tasks(vv).assignedUAV = bestRelocJ;
                        tasks(vv).status = 'assigned';
                        infos{bestRelocJ} = refreshFast(Qs{bestRelocJ}, locked(bestRelocJ), t0_arr(bestRelocJ), ...
                            D_anc(bestRelocJ, :), D_tt_uav{bestRelocJ}, tauNom, tauStr, deltaExec, taskDeadlines, nomCap);
                        ok = true;
                        v_displaced = 0;
                        return;
                    end

                    % 2. Recurse if depth > 1
                    if depth > 1
                        [subOk, v_sub] = relocateChain(vv, w_root, depth - 1, [visited, vv], allowDisp);
                        if subOk
                            ok = true;
                            v_displaced = v_sub;
                            return;
                        end
                    end

                    % 3. Displace if allowed and lower priority
                    if allowDisp && taskPriority(vv) < w_root
                        tasks(vv).assignedUAV = 0;
                        tasks(vv).status = 'unassigned';
                        ok = true;
                        v_displaced = vv;
                        return;
                    end
                end

                Qs = Q_snap_all;
                infos = info_snap_all;
                for kk = 1:N_K
                    tasks(kk).assignedUAV = tasks_snap_assignedUAV(kk);
                    tasks(kk).status = tasks_snap_status{kk};
                end
            end
        end
    end

    function lam = computeLambda()
        L1 = 0;
        L3_mig = 0;
        for kk = 1:N_K
            if remMask(kk)
                uk = tasks(kk).assignedUAV;
                if uk == 0
                    L1 = L1 + taskPriority(kk);
                elseif uk ~= u0(kk)
                    L3_mig = L3_mig + 1;
                end
            end
        end
        L2 = 0;
        L3_make = 0;
        for ii = 1:N_U
            L2 = L2 + max(0, infos{ii}.n + infos{ii}.c_i - nomCap);
            L3_make = L3_make + infos{ii}.T_i;
        end
        lam = [L1, L2, L3_make + lambda_m_eff * L3_mig];
    end

end

%% ===================== FAST LOCAL SUBFUNCTIONS =====================

function info = refreshFast(Q, locked, t0, D_anc_i, D_tt_i, tauNom, tauStr, ~, taskDeadlines, nomCap)
n = numel(Q);
c_i = (locked > 0);
e_i = n - nomCap;
q_i = n + 1 - nomCap;

C        = zeros(1, n);
slack    = zeros(1, n);
execUsed = zeros(1, n);

if n > 0
    C_prev = t0;
    for j = 1:n
        kj = Q(j);
        if j <= e_i
            exec_j = tauStr(kj);
        else
            exec_j = tauNom(kj);
        end
        execUsed(j) = exec_j;
        if j == 1
            tt = D_anc_i(kj);
        else
            tt = D_tt_i(Q(j - 1), kj);
        end
        C_curr = C_prev + tt + exec_j;
        C(j) = C_curr;
        slack(j) = taskDeadlines(kj) - C_curr;
        C_prev = C_curr;
    end
    T_i = C(n);
else
    T_i = t0;
end

F = zeros(1, n + 1);
F(n + 1) = Inf;
for j = n:-1:1
    if slack(j) < F(j + 1)
        F(j) = slack(j);
    else
        F(j) = F(j + 1);
    end
end

G = zeros(1, n);
if q_i >= 1 && q_i <= n
    G(q_i) = slack(q_i);
    for r = (q_i + 1):n
        if slack(r) < G(r - 1)
            G(r) = slack(r);
        else
            G(r) = G(r - 1);
        end
    end
end

info.n        = n;
info.c_i      = c_i;
info.Q        = Q;
info.locked   = locked;
info.t0       = t0;
info.e_i      = e_i;
info.q_i      = q_i;
info.C        = C;
info.slack    = slack;
info.execUsed = execUsed;
info.F        = F;
info.G        = G;
info.T_i      = T_i;
end

function [Q_new, U_scr] = screenFast(Q, locked, t0, D_anc_i, D_tt_i, tauNom, tauStr, deltaExec, taskDeadlines, nomCap)
U_scr = [];
Q_new = Q;
while true
    info = refreshFast(Q_new, locked, t0, D_anc_i, D_tt_i, tauNom, tauStr, deltaExec, taskDeadlines, nomCap);
    n = info.n;
    found = false;
    for j = n:-1:1
        if info.slack(j) < 0
            U_scr(end+1) = Q_new(j); %#ok<AGROW>
            Q_new(j) = [];
            found = true;
            break;
        end
    end
    if ~found
        break;
    end
end
end

function [cost, margin, b_tot] = evalInsertFast(k, p, info, D_anc_i, D_tt_i, tauNom, tauStr, deltaExec, taskDeadlines, opts, SP_ki, u0_k, uav_i, lambda_m_eff)
Q   = info.Q;
n   = info.n;
q_i = info.q_i;

if p == 1
    C_prev = info.t0;
    fin = D_anc_i(k);
    if n >= 1
        qp = Q(1);
        fout = D_tt_i(k, qp);
        sh   = D_anc_i(qp);
    else
        fout = 0;
        sh   = 0;
    end
else
    qprev = Q(p - 1);
    C_prev = info.C(p - 1);
    fin = D_tt_i(qprev, k);
    if p <= n
        qp = Q(p);
        fout = D_tt_i(k, qp);
        sh   = D_tt_i(qprev, qp);
    else
        fout = 0;
        sh   = 0;
    end
end

if opts.thresholdBlind
    exec_k = tauNom(k);
    delta_c = 0;
elseif q_i >= 1 && p <= q_i
    exec_k = tauStr(k);
    delta_c = 0;
elseif q_i >= 1 && p > q_i
    exec_k = tauNom(k);
    delta_c = deltaExec(Q(q_i));
else
    exec_k = tauNom(k);
    delta_c = 0;
end

b_tot = fin + fout - sh + exec_k + delta_c;
C_k   = C_prev + delta_c + fin + exec_k;

if delta_c > 0
    mid_slack = info.G(p - 1) - delta_c;
    if mid_slack < 0
        cost = Inf; margin = -Inf; b_tot = Inf;
        return;
    end
else
    mid_slack = Inf;
end

s_k_slack = taskDeadlines(k) - C_k;
if s_k_slack < 0
    cost = Inf; margin = -Inf; b_tot = Inf;
    return;
end

tail_slack = info.F(p) - b_tot;
if tail_slack < 0
    cost = Inf; margin = -Inf; b_tot = Inf;
    return;
end

margin = s_k_slack;
if tail_slack < margin; margin = tail_slack; end
if mid_slack < margin;  margin = mid_slack;  end

cost = b_tot * (1 + opts.mu / (margin + opts.tau_bar)) ...
     + opts.kappa_s * exec_k * SP_ki ...
     + lambda_m_eff * (uav_i ~= u0_k);
end

function g_r = removalGainFast(r, info, D_anc_i, D_tt_i, deltaExec)
Q   = info.Q;
n   = info.n;
e_i = info.e_i;
k_r = Q(r);

if r == 1
    fin = D_anc_i(k_r);
    if n > 1
        qnext = Q(2);
        fout = D_tt_i(k_r, qnext);
        sh   = D_anc_i(qnext);
    else
        fout = 0;
        sh   = 0;
    end
else
    qprev = Q(r - 1);
    fin = D_tt_i(qprev, k_r);
    if r < n
        qnext = Q(r + 1);
        fout = D_tt_i(k_r, qnext);
        sh   = D_tt_i(qprev, qnext);
    else
        fout = 0;
        sh   = 0;
    end
end

if e_i >= 1 && r > e_i && e_i <= n
    relief = deltaExec(Q(e_i));
else
    relief = 0;
end

g_r = (fin + fout - sh) + info.execUsed(r) + relief;
end

function [feasible, dT] = evalIntraFast(r, p, info, D_anc_i, D_tt_i, tauNom, tauStr, taskDeadlines)
if r == p
    feasible = true; dT = 0;
    return;
end

Q   = info.Q;
n   = info.n;
e_i = info.e_i;

if p < r
    a = p; b = r;
    Q_sub = [Q(r), Q(p:(r-1))];
else
    a = r; b = p;
    Q_sub = [Q((r+1):p), Q(r)];
end

if a == 1
    C_curr = info.t0;
else
    C_curr = info.C(a - 1);
end

for jj = 1:(b - a + 1)
    j = a + jj - 1;
    kj = Q_sub(jj);
    if j <= e_i
        exec_j = tauStr(kj);
    else
        exec_j = tauNom(kj);
    end
    if jj == 1
        if a == 1
            tt = D_anc_i(kj);
        else
            tt = D_tt_i(Q(a - 1), kj);
        end
    else
        tt = D_tt_i(Q_sub(jj - 1), kj);
    end
    C_curr = C_curr + tt + exec_j;
    if C_curr > taskDeadlines(kj)
        feasible = false;
        dT = Inf;
        return;
    end
end

last_kj = Q_sub(end);
if b < n
    qb1 = Q(b + 1);
    newArrival  = C_curr + D_tt_i(last_kj, qb1);
    origArrival = info.C(b) + D_tt_i(Q(b), qb1);
    dT = newArrival - origArrival;
else
    dT = C_curr - info.C(n);
end

if info.F(b + 1) < dT
    feasible = false;
    dT = Inf;
    return;
end
feasible = true;
end

function SP = computeScarcityFast(remMask, taskExec, capMatrix, reqMatrix, t0_arr, tEnd, nPayloads, theta_max)
N_K = numel(remMask);
N_U = size(capMatrix, 1);

T_rem = max(tEnd - t0_arr, eps);
theta = zeros(1, nPayloads);
for l = 1:nPayloads
    num = sum(taskExec(remMask(:) & reqMatrix(:, l)));
    den = sum(T_rem(capMatrix(:, l)'));
    if den > 0
        theta(l) = num / den;
    else
        theta(l) = theta_max;
    end
end

theta_capped = min(theta, theta_max);
SP = zeros(N_K, N_U);
remIdx = find(remMask);
for idx = 1:numel(remIdx)
    k = remIdx(idx);
    notReq = ~reqMatrix(k, :);
    for i = 1:N_U
        mask = capMatrix(i, :) & notReq;
        if any(mask)
            SP(k, i) = sum(theta_capped(mask));
        end
    end
end
end
