function [uavs, tasks, planLog] = multistart_greedy_plan(uavs, tasks, U, t, cfg, opts)
% MULTISTART_GREEDY_PLAN  Equal-compute baseline: multi-start randomised whole-fleet greedy.
%   1. Measure the work NOVEL would spend on this same state (novel_plan_counted on a
%      copy; its result is discarded). The measurement is not counted as baseline work.
%   2. Start 1 is the unchanged whole-fleet greedy plan (earliest deadline first).
%   3. Further starts run the same whole-fleet greedy insertion with a perturbed task
%      order: the EDF order with random swaps, seeded from cfg.novelSeed, the plan
%      time and the start number, so the result is deterministic.
%   4. Keep the plan with the most planned on-time waiting tasks (tie: more total slack).
%   5. Stop starting new plans once the baseline's own work reaches NOVEL's work.
%      A start that has begun is finished, so the work can overshoot the target a little.
%   Work unit: one queue evaluation (finishTimes call), counted in greedy_plan_counted
%   and in the scoring of each candidate, the same unit as novel_plan's workUnits.
%   The greedy start is counted for both methods.

tStart = tic;
if nargin < 6 || isempty(opts), opts = struct(); end
nSwapFrac = 0.25;                      % swaps per start = max(1, round(0.25 * number of tasks))
if isfield(opts, 'swapFrac'), nSwapFrac = opts.swapFrac; end

[~, ~, nLog] = novel_plan_counted(uavs, tasks, U, t, cfg, struct());
target = nLog.work.total;
tStart = tic;   % plan time excludes the measurement of NOVEL's work

u0 = [tasks.assignedUAV];
[ub, tb, gLog] = greedy_plan_counted(uavs, tasks, U, t, cfg, true);
work = gLog.workUnits;
[bestN, bestS, scoreWork] = scorePlan(ub, tb, t, cfg);
work = work + scoreWork;
bestU = ub; bestT = tb; bestLog = gLog;
nStarts = 1;

% Tasks that whole-fleet greedy places, in EDF order (same construction as greedy_plan).
tasksToPlace = placeSet(uavs, tasks, U, t, cfg);
[~, ord] = sortrows([reshape([tasks(tasksToPlace).deadline], [], 1), tasksToPlace(:)]);
edf = tasksToPlace(ord);

savedRng = rng();
restoreRng = onCleanup(@() rng(savedRng));
base = 12345;
if isfield(cfg, 'novelSeed') && ~isempty(cfg.novelSeed), base = cfg.novelSeed; end

while work < target && numel(edf) >= 2
    nStarts = nStarts + 1;
    rng(mod(double(base) * 1000 + round(t) + 104729 * nStarts, 2^32 - 1), 'twister');
    order = edf;
    nSw = max(1, round(nSwapFrac * numel(order)));
    for s = 1:nSw
        ij = randperm(numel(order), 2);
        order(ij) = order(fliplr(ij));
    end
    [uc, tc, cLog] = greedy_plan_counted(uavs, tasks, U, t, cfg, true, order);
    work = work + cLog.workUnits;
    [nc, sc, scoreWork] = scorePlan(uc, tc, t, cfg);
    work = work + scoreWork;
    if nc > bestN || (nc == bestN && sc > bestS + 1e-9)
        bestN = nc; bestS = sc; bestU = uc; bestT = tc; bestLog = cLog;
    end
end

uavs = bestU; tasks = bestT;
planLog = bestLog;
u1 = [tasks.assignedUAV];
dropped = find(u1 == 0 & u0 > 0);
planLog.screened = struct('taskIdx', num2cell(dropped), 'fromUAV', num2cell(u0(dropped)));
planLog.screened_count = numel(dropped);
planLog.displaced_count = 0;
planLog.elapsed_ms = toc(tStart) * 1000;   % excludes the measurement of NOVEL's work
planLog.work = struct('total', work, 'target', target, 'starts', nStarts, ...
    'novelGreedy', nLog.work.greedy, 'novelDrop', nLog.work.drop, 'novelLns', nLog.work.lns);
end

function S = placeSet(uavs, tasks, U, t, cfg)
% The set of tasks whole-fleet greedy re-places: U plus every waiting queued task.
dt = cfg.sim.dt;
execT = ceil([tasks.execTime] / dt) * dt;
Q = {};
for i = 1:numel(uavs)
    q = reshape(uavs(i).queue, 1, []);
    a = uavs(i).assignedTask;
    if a > 0 && ~isempty(q) && q(1) == a && isfield(tasks, 'onStationUAV') && ...
            ~isempty(tasks(a).onStationUAV) && tasks(a).onStationUAV == i && ~isnan(tasks(a).arrivalTime)
        q(1) = [];
    end
    Q{end+1} = q; %#ok<AGROW>
end
S = union(reshape(U, 1, []), [Q{:}]);
S = reshape(S, 1, []);
end

function [n, s, w] = scorePlan(uavs, tasks, t, cfg)
% Planned on-time waiting tasks and their total slack, in greedy_plan's timing model
% (same lock rule and rounding as novel_plan's evaluate).
dt = cfg.sim.dt;
loc = vertcat(tasks.location);
execT = ceil([tasks.execTime] / dt) * dt;
lastOk = ceil([tasks.deadline] / dt) * dt - dt;
n = 0; s = 0; w = 0;
for i = 1:numel(uavs)
    q = reshape(uavs(i).queue, 1, []);
    t0 = t; pos = uavs(i).position; locked = false;
    a = uavs(i).assignedTask;
    if a > 0 && ~isempty(q) && q(1) == a && isfield(tasks, 'onStationUAV') && ...
            ~isempty(tasks(a).onStationUAV) && tasks(a).onStationUAV == i && ~isnan(tasks(a).arrivalTime)
        locked = true;
        q(1) = [];
        t0 = max(t, tasks(a).arrivalTime + execT(a));
        pos = tasks(a).location;
    end
    w = w + 1;   % one queue evaluation, also for an empty queue (as in novel_plan)
    if isempty(q), continue; end
    pts = [pos; loc(q, :)];
    legs = ceil(sqrt(sum(diff(pts, 1, 1).^2, 2))' / (uavs(i).speed * dt)) * dt;
    if ~locked, legs(1) = max(0, legs(1) - dt); end
    C = t0 + cumsum(legs + execT(q));
    on = C <= lastOk(q);
    n = n + sum(on);
    s = s + sum(lastOk(q(on)) - C(on));
end
end
