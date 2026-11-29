function result = sim(cfg, mode, opts)
% SIM  Run one full mission timeline under STAR policy (Headless Batch).
%   result = sim(cfg)              — STAR-Full defaults
%   result = sim(cfg, mode)        — mode: 'star-full' or 'star-realloc'
%   result = sim(cfg, mode, opts)  — override star_params defaults
%
% Mirrors V2/BDTR/matlab/sim.m: same event loop, physics, and move_fleet_step.
% Calls STAR allocation/reallocation instead of BDTR.

if nargin < 2 || isempty(mode)
    mode = 'star-full';
end
if nargin < 3 || isempty(opts)
    opts = struct();
end

% Build opts from star_params with mode-specific defaults
switch lower(mode)
    case 'star-full'
        defaultOpts = star_params(struct('initMode', 'star', 'reallocMode', 'star'));
    case 'star-realloc'
        defaultOpts = star_params(struct('initMode', 'bdtr', 'reallocMode', 'star'));
    case 'star-init-bdtr-realloc'
        defaultOpts = star_params(struct('initMode', 'star', 'reallocMode', 'bdtr'));
    otherwise
        error('sim:unknownMode', 'Expected mode "star-full", "star-realloc", or "star-init-bdtr-realloc", got "%s".', mode);
end

% Merge user overrides
fns = fieldnames(opts);
for f = 1:numel(fns)
    defaultOpts.(fns{f}) = opts.(fns{f});
end
opts = defaultOpts;

uavs  = makeFleet(cfg);
tasks = makeTaskSet(cfg);

% Precompute pairwise task Euclidean distance matrix once per simulation
taskLocsAll = vertcat(tasks.location);
dx_all = taskLocsAll(:, 1) - taskLocsAll(:, 1)';
dy_all = taskLocsAll(:, 2) - taskLocsAll(:, 2)';
dz_all = taskLocsAll(:, 3) - taskLocsAll(:, 3)';
D_dist = sqrt(dx_all.^2 + dy_all.^2 + dz_all.^2);

events = struct('time', {}, 'taskIdx', {}, 'oldUAV', {}, 'newUAV', {}, 'trigger', {}, 'reason', {});
solverTimes = [];  % milliseconds per PLAN call
totalScreened = 0;
totalDisplaced = 0;
refineTraces = {};

% ---- Initial allocation at t=0 ----
initTasks = find([tasks.releaseTime] <= 0);
pendingTasks = find([tasks.releaseTime] > 0);
for pIdx = pendingTasks
    tasks(pIdx).status = 'pending';
end

if ~isempty(initTasks)
    if strcmp(opts.initMode, 'bdtr')
        % Use BDTR's exact t=0 greedy allocation (STAR-Realloc mode)
        [uavs, tasks, ev0] = bdtrInitialAllocation(uavs, tasks, initTasks);
        events = [events, ev0];
    else
        % STAR-Full: use star_plan at t=0
        prevUAV = [tasks.assignedUAV];
        for k = initTasks
            tasks(k).status = 'unassigned';
        end
        [uavs, tasks, ~, pLog] = star_plan(uavs, tasks, initTasks, 1:numel(uavs), 0, cfg, opts, D_dist);
        solverTimes(end+1) = pLog.elapsed_ms; %#ok<AGROW>
        totalScreened = totalScreened + pLog.screened_count;
        totalDisplaced = totalDisplaced + pLog.displaced_count;
        if opts.traceRefine && ~isempty(pLog.refineTrace)
            refineTraces{end+1} = pLog.refineTrace; %#ok<AGROW>
        end
        events = logStarPlanEvents(events, tasks, prevUAV, pLog, 0, true, []);
    end
end

for t = 0:cfg.sim.dt:cfg.sim.tEnd

    % ---- Dynamic Midway Task Release ----
    for j = 1:numel(tasks)
        if strcmp(tasks(j).status, 'pending') && t >= tasks(j).releaseTime
            if strcmp(opts.reallocMode, 'star')
                prevUAV = [tasks.assignedUAV];
                tasks(j).status = 'unassigned';
                U_in = find(strcmp({tasks.status}, 'unassigned') & [tasks.releaseTime] <= t & [tasks.deadline] > t);
                [uavs, tasks, ~, pLog] = star_plan(uavs, tasks, U_in, 1:numel(uavs), t, cfg, opts, D_dist);
                solverTimes(end+1) = pLog.elapsed_ms; %#ok<AGROW>
                totalScreened = totalScreened + pLog.screened_count;
                totalDisplaced = totalDisplaced + pLog.displaced_count;
                if opts.traceRefine && ~isempty(pLog.refineTrace)
                    refineTraces{end+1} = pLog.refineTrace; %#ok<AGROW>
                end
                events = logStarPlanEvents(events, tasks, prevUAV, pLog, t, false, []);
            else
                [uavs, tasks, evRel] = bdtrAssignSingleTask(uavs, tasks, j, t);
                events = [events, evRel]; %#ok<AGROW>
            end
        end
    end

    [uavs, justChanged, degradedUAVs, degradedCaps] = fireCapabilityChanges(uavs, cfg, t);

    % ---- Reactive trigger: on the tick capability loss lands ----
    if justChanged
        for dIdx = 1:numel(degradedUAVs)
            u_fail = degradedUAVs(dIdx);
            events(end+1) = struct('time', t, 'taskIdx', 0, 'oldUAV', 0, 'newUAV', u_fail, ...
                'trigger', 'degradation', 'reason', degradedCaps{dIdx}); %#ok<AGROW>

            if strcmp(opts.reallocMode, 'star')
                % STAR reallocation: collect displaced + previously unassigned tasks, then run star_plan
                prevUAV = [tasks.assignedUAV];
                [uavs, tasks, U_displaced, evDisp] = starDisplaceInfeasible(uavs, tasks, u_fail, t);
                events = [events, evDisp]; %#ok<AGROW>

                U_unassigned = find(strcmp({tasks.status}, 'unassigned') & [tasks.releaseTime] <= t & [tasks.deadline] > t);
                U_in = unique([U_displaced(:)', U_unassigned(:)']);

                [uavs, tasks, ~, pLog] = star_plan(uavs, tasks, U_in, ...
                    [u_fail], t, cfg, opts, D_dist);
                solverTimes(end+1) = pLog.elapsed_ms; %#ok<AGROW>
                totalScreened = totalScreened + pLog.screened_count;
                totalDisplaced = totalDisplaced + pLog.displaced_count;
                if opts.traceRefine && ~isempty(pLog.refineTrace)
                    refineTraces{end+1} = pLog.refineTrace; %#ok<AGROW>
                end

                events = logStarPlanEvents(events, tasks, prevUAV, pLog, t, false, U_displaced);
            else
                [uavs, tasks, evBDTR] = bdtrReallocation(uavs, tasks, u_fail, t, cfg);
                events = [events, evBDTR]; %#ok<AGROW>
            end
        end
    end

    % ---- Deadline expiry sweep: fail any unfinished task whose deadline has passed ----
    for j = 1:numel(tasks)
        if ~strcmp(tasks(j).status, 'complete') && ~strcmp(tasks(j).status, 'failed') && ~strcmp(tasks(j).status, 'pending')
            if t >= tasks(j).deadline
                tasks(j).status = 'failed';
                i = tasks(j).assignedUAV;
                if i > 0 && i <= numel(uavs)
                    uavs(i).queue = uavs(i).queue(uavs(i).queue ~= j);
                    if uavs(i).assignedTask == j
                        if ~isempty(uavs(i).queue)
                            uavs(i).assignedTask = uavs(i).queue(1);
                        else
                            uavs(i).assignedTask = 0;
                        end
                    end
                end
            end
        end
    end

    [uavs, tasks] = moveFleet(uavs, tasks, t, cfg.sim.dt, cfg);
end

result.uavs     = uavs;
result.tasks    = tasks;
result.events   = events;
result.metrics  = computeMissionMetrics(uavs, tasks, events, cfg, solverTimes, totalScreened, totalDisplaced);
result.strategy = mode;
result.solverTimes = solverTimes;
if opts.traceRefine
    result.refineTraces = refineTraces;
end

end

%% ======================= STAR EVENT LOGGING =======================

function events = logStarPlanEvents(events, tasks, prevUAV, pLog, t, isInitial, displacedFromFail)
screenedIds = [];
if isfield(pLog, 'screened') && ~isempty(pLog.screened)
    screenedIds = [pLog.screened.taskIdx];
    for si = 1:numel(pLog.screened)
        s = pLog.screened(si);
        events(end+1) = struct('time', t, 'taskIdx', s.taskIdx, ...
            'oldUAV', s.fromUAV, 'newUAV', 0, ...
            'trigger', 'screen', 'reason', 'STAR-Screen'); %#ok<AGROW>
    end
end

for k = 1:numel(tasks)
    if strcmp(tasks(k).status, 'complete') || strcmp(tasks(k).status, 'failed') || strcmp(tasks(k).status, 'pending')
        continue;
    end
    oldU = prevUAV(k);
    newU = tasks(k).assignedUAV;
    wasScreened = any(screenedIds == k);

    if isInitial
        if newU > 0
            events(end+1) = struct('time', t, 'taskIdx', k, ...
                'oldUAV', 0, 'newUAV', newU, ...
                'trigger', 'initial', 'reason', 'STAR-Initial'); %#ok<AGROW>
        end
    else
        if newU > 0 && (newU ~= oldU || wasScreened)
            events(end+1) = struct('time', t, 'taskIdx', k, ...
                'oldUAV', oldU, 'newUAV', newU, ...
                'trigger', 'reactive', 'reason', 'STAR-Realloc'); %#ok<AGROW>
        elseif newU == 0 && oldU > 0 && ~wasScreened && ~any(displacedFromFail == k)
            events(end+1) = struct('time', t, 'taskIdx', k, ...
                'oldUAV', oldU, 'newUAV', 0, ...
                'trigger', 'reactive', 'reason', 'STAR-Displace'); %#ok<AGROW>
        end
    end
end
end

%% ======================= STAR DISPLACEMENT =======================

function [uavs, tasks, U_displaced, evDisp] = starDisplaceInfeasible(uavs, tasks, u_fail, t)
% Mirror BDTR's Phase 1: remove infeasible tasks from u_fail's queue.
% Returns them in U_displaced for star_plan to handle.
evDisp = struct('time', {}, 'taskIdx', {}, 'oldUAV', {}, 'newUAV', {}, 'trigger', {}, 'reason', {});
U_displaced = [];

q_fail = uavs(u_fail).queue;
k_invalid = [];
for idx = 1:numel(q_fail)
    k = q_fail(idx);
    if ~isFeasible(tasks(k).requiredCap, uavs(u_fail).capabilities)
        k_invalid(end+1) = k; %#ok<AGROW>
    end
end

if ~isempty(k_invalid)
    uavs(u_fail).queue = setdiff(uavs(u_fail).queue, k_invalid, 'stable');
    if ismember(uavs(u_fail).assignedTask, k_invalid)
        tasks(uavs(u_fail).assignedTask).arrivalTime = NaN;
        if isfield(tasks, 'onStationUAV')
            tasks(uavs(u_fail).assignedTask).onStationUAV = 0;
        end
        if ~isempty(uavs(u_fail).queue)
            uavs(u_fail).assignedTask = uavs(u_fail).queue(1);
        else
            uavs(u_fail).assignedTask = 0;
        end
    end

    for idx = 1:numel(k_invalid)
        k = k_invalid(idx);
        tasks(k).arrivalTime = NaN;
        if isfield(tasks, 'onStationUAV')
            tasks(k).onStationUAV = 0;
        end
        tasks(k).assignedUAV = 0;
        tasks(k).status = 'unassigned';
        U_displaced(end+1) = k; %#ok<AGROW>
    end
end
end

%% ======================= BDTR FALLBACK ALLOCATION =======================

function [uavs, tasks, ev0] = bdtrInitialAllocation(uavs, tasks, taskIndices)
% Exact copy of BDTR's initial allocation (for STAR-Realloc mode).
if nargin < 3 || isempty(taskIndices)
    taskIndices = 1:numel(tasks);
end
ev0 = struct('time', {}, 'taskIdx', {}, 'oldUAV', {}, 'newUAV', {}, 'trigger', {}, 'reason', {});

subPriorities = [tasks(taskIndices).priority];
[~, ord] = sortrows([-subPriorities(:), taskIndices(:)]);
orderedTasks = taskIndices(ord);

for idx = 1:numel(orderedTasks)
    k = orderedTasks(idx);
    req = tasks(k).requiredCap;
    cand = [];
    for u = 1:numel(uavs)
        if isFeasible(req, uavs(u).capabilities)
            cand(end+1) = u; %#ok<AGROW>
        end
    end
    if isempty(cand)
        tasks(k).status = 'atrisk';
        tasks(k).atriskReason = 'Capability';
    else
        loads = arrayfun(@(u) numel(u.queue), uavs(cand));
        minLoad = min(loads);
        candMin = cand(loads == minLoad);
        u_target = min(candMin);
        uavs(u_target).queue(end+1) = k;
        tasks(k).assignedUAV = u_target;
        tasks(k).status = 'assigned';
        ev0(end+1) = struct('time', 0, 'taskIdx', k, 'oldUAV', 0, 'newUAV', u_target, ...
            'trigger', 'initial', 'reason', 'BDTR-Initial'); %#ok<AGROW>
    end
end

for i = 1:numel(uavs)
    if ~isempty(uavs(i).queue)
        uavs(i).assignedTask = uavs(i).queue(1);
    end
end
end

function [uavs, tasks, evRel] = bdtrAssignSingleTask(uavs, tasks, k, t)
evRel = struct('time', {}, 'taskIdx', {}, 'oldUAV', {}, 'newUAV', {}, 'trigger', {}, 'reason', {});
req = tasks(k).requiredCap;
cand = [];
for u = 1:numel(uavs)
    if isFeasible(req, uavs(u).capabilities)
        cand(end+1) = u; %#ok<AGROW>
    end
end
if isempty(cand)
    tasks(k).status = 'atrisk';
    tasks(k).atriskReason = 'Capability';
else
    loads = arrayfun(@(u) numel(u.queue), uavs(cand));
    minLoad = min(loads);
    candMin = cand(loads == minLoad);
    u_target = min(candMin);
    uavs(u_target).queue(end+1) = k;
    tasks(k).assignedUAV = u_target;
    tasks(k).status = 'assigned';
    if uavs(u_target).assignedTask == 0
        uavs(u_target).assignedTask = k;
    end
    evRel(end+1) = struct('time', t, 'taskIdx', k, 'oldUAV', 0, 'newUAV', u_target, ...
        'trigger', 'reactive', 'reason', 'BDTR-MidwayRelease'); %#ok<AGROW>
end
end

function [uavs, tasks, evBDTR] = bdtrReallocation(uavs, tasks, u_fail, t, ~)
evBDTR = struct('time', {}, 'taskIdx', {}, 'oldUAV', {}, 'newUAV', {}, 'trigger', {}, 'reason', {});

q_fail = uavs(u_fail).queue;
k_invalid = [];
for idx = 1:numel(q_fail)
    k = q_fail(idx);
    if ~isFeasible(tasks(k).requiredCap, uavs(u_fail).capabilities)
        k_invalid(end+1) = k; %#ok<AGROW>
    end
end

if ~isempty(k_invalid)
    priK = [tasks(k_invalid).priority];
    [~, ordK] = sortrows([-priK(:), k_invalid(:)]);
    k_invalid = k_invalid(ordK);

    uavs(u_fail).queue = setdiff(uavs(u_fail).queue, k_invalid, 'stable');
    if ismember(uavs(u_fail).assignedTask, k_invalid)
        tasks(uavs(u_fail).assignedTask).arrivalTime = NaN;
        if ~isempty(uavs(u_fail).queue)
            uavs(u_fail).assignedTask = uavs(u_fail).queue(1);
        else
            uavs(u_fail).assignedTask = 0;
        end
    end

    for idx = 1:numel(k_invalid)
        k = k_invalid(idx);
        tasks(k).arrivalTime = NaN;
        req = tasks(k).requiredCap;
        u_cand = [];
        for u = 1:numel(uavs)
            if isFeasible(req, uavs(u).capabilities)
                u_cand(end+1) = u; %#ok<AGROW>
            end
        end
        if ~isempty(u_cand)
            loads = arrayfun(@(u) numel(u.queue), uavs(u_cand));
            minLoad = min(loads);
            candMin = u_cand(loads == minLoad);
            u_target = min(candMin);

            uavs(u_target).queue(end+1) = k;
            tasks(k).assignedUAV = u_target;
            tasks(k).status = 'assigned';
            tasks(k).atriskReason = '';
            if uavs(u_target).assignedTask == 0
                uavs(u_target).assignedTask = k;
            end
            evBDTR(end+1) = struct('time', t, 'taskIdx', k, 'oldUAV', u_fail, 'newUAV', u_target, ...
                'trigger', 'reactive', 'reason', 'BDTR-Phase1-Offload'); %#ok<AGROW>
        else
            tasks(k).assignedUAV = 0;
            tasks(k).status = 'atrisk';
            tasks(k).atriskReason = 'Capability';
        end
    end
end

u_donor = setdiff(1:numel(uavs), u_fail);

while true
    if isempty(u_donor)
        break;
    end

    donor_loads = arrayfun(@(u) numel(u.queue), uavs(u_donor));
    maxLoad = max(donor_loads);
    candMax = u_donor(donor_loads == maxLoad);
    u_d = min(candMax);

    loadDiff = numel(uavs(u_d).queue) - numel(uavs(u_fail).queue);
    if loadDiff <= 1
        break;
    end

    candTasks = uavs(u_d).queue;
    swappable = [];
    for qIdx = candTasks
        if isFeasible(tasks(qIdx).requiredCap, uavs(u_fail).capabilities)
            if qIdx == uavs(u_d).assignedTask && ~isnan(tasks(qIdx).arrivalTime) && (t - tasks(qIdx).arrivalTime) > 0
                continue;
            end
            swappable(end+1) = qIdx; %#ok<AGROW>
        end
    end

    if ~isempty(swappable)
        k_star = swappable(1);

        uavs(u_d).queue = uavs(u_d).queue(uavs(u_d).queue ~= k_star);
        if uavs(u_d).assignedTask == k_star
            if ~isempty(uavs(u_d).queue)
                uavs(u_d).assignedTask = uavs(u_d).queue(1);
            else
                uavs(u_d).assignedTask = 0;
            end
        end

        uavs(u_fail).queue(end+1) = k_star;
        if uavs(u_fail).assignedTask == 0
            uavs(u_fail).assignedTask = k_star;
        end
        tasks(k_star).assignedUAV = u_fail;
        tasks(k_star).status = 'assigned';
        tasks(k_star).atriskReason = '';
        tasks(k_star).arrivalTime = NaN;

        evBDTR(end+1) = struct('time', t, 'taskIdx', k_star, 'oldUAV', u_d, 'newUAV', u_fail, ...
            'trigger', 'reactive', 'reason', 'BDTR-Phase2-PullBack'); %#ok<AGROW>
    else
        u_donor = setdiff(u_donor, u_d);
    end
end
end

%% ======================= STATE CONSTRUCTION =======================

function uavs = makeFleet(cfg)
n = numel(cfg.uav);
uavs = repmat(struct('name','', 'position',[0 0 0], 'capabilities',{{}}, ...
    'speed',0, 'assignedTask',0, 'queue',[]), 1, n);
for i = 1:n
    uavs(i).name         = cfg.uav(i).name;
    uavs(i).position     = cfg.uav(i).position;
    uavs(i).capabilities = cfg.uav(i).capabilities;
    uavs(i).speed        = cfg.uav(i).speed;
    uavs(i).assignedTask = 0;
    uavs(i).queue        = [];
end
end

function tasks = makeTaskSet(cfg)
n = numel(cfg.task);
tasks = repmat(struct('name','', 'location',[0 0 0], 'requiredCap',{{}}, ...
    'execTime',0, 'priority',1, 'deadline',Inf, 'assignedUAV',0, ...
    'status','unassigned', 'atriskReason','', ...
    'completeTime',NaN, 'arrivalTime',NaN, 'releaseTime',0), 1, n);
for j = 1:n
    tasks(j).name        = cfg.task(j).name;
    tasks(j).location    = cfg.task(j).location;
    tasks(j).requiredCap = cfg.task(j).requiredCap;
    tasks(j).execTime    = cfg.task(j).execTime;
    tasks(j).priority    = cfg.task(j).priority;
    tasks(j).deadline    = cfg.task(j).deadline;
    if isfield(cfg.task(j), 'releaseTime') && ~isempty(cfg.task(j).releaseTime)
        tasks(j).releaseTime = cfg.task(j).releaseTime;
    else
        tasks(j).releaseTime = 0;
    end
end
end

%% ======================= FEASIBILITY =======================

function ok = isFeasible(requiredCap, uavCapabilities)
ok = all(ismember(requiredCap, uavCapabilities));
end

%% ======================= CAPABILITY CHANGES =======================

function [uavs, changed, degradedUAVs, degradedCaps] = fireCapabilityChanges(uavs, cfg, t)
changed = false;
degradedUAVs = [];
degradedCaps = {};

if isfield(cfg, 'capabilityChanges')
    cList = cfg.capabilityChanges;
elseif isfield(cfg, 'capabilityChange')
    cList = cfg.capabilityChange;
else
    return;
end

for k = 1:numel(cList)
    cc = cList(k);
    if t >= cc.changeTime
        i = cc.uavIndex;
        if ismember(cc.capability, uavs(i).capabilities)
            uavs(i).capabilities = uavs(i).capabilities(~strcmp(uavs(i).capabilities, cc.capability));
            changed = true;
            degradedUAVs(end+1) = i; %#ok<AGROW>
            degradedCaps{end+1} = cc.capability; %#ok<AGROW>
        end
    end
end
end

%% ======================= MOVEMENT =======================

function [uavs, tasks] = moveFleet(uavs, tasks, t, dt, cfg)
[uavs, tasks] = move_fleet_step(uavs, tasks, t, dt, cfg);
end

%% ======================= METRICS =======================

function metrics = computeMissionMetrics(uavs, tasks, events, cfg, solverTimes, totalScreened, totalDisplaced)
nT = numel(tasks);

feasibleCount = 0;
for j = 1:nT
    if strcmp(tasks(j).status, 'complete')
        feasibleCount = feasibleCount + 1;
    elseif strcmp(tasks(j).status, 'assigned')
        i = tasks(j).assignedUAV;
        if i > 0 && i <= numel(uavs) && isFeasible(tasks(j).requiredCap, uavs(i).capabilities)
            feasibleCount = feasibleCount + 1;
        end
    end
end
metrics.feasibilityRate = feasibleCount / nT;
metrics.completionRate  = sum(strcmp({tasks.status}, 'complete')) / nT;
metrics.failedRate      = sum(strcmp({tasks.status}, 'failed')) / nT;
metrics.reallocationCount = sum(strcmp({events.trigger}, 'reactive') | strcmp({events.trigger}, 'reactive-preempt'));
metrics.preemptionCount   = sum(strcmp({events.trigger}, 'reactive-preempt'));

completeTimes = [tasks(strcmp({tasks.status}, 'complete')).completeTime];
if isempty(completeTimes)
    metrics.meanCompletionTime = NaN;
else
    metrics.meanCompletionTime = mean(completeTimes);
end

% Paper metrics (CRI, R_task, R_time, ThroughputRecovery + legacy audit)
pm = compute_paper_metrics(tasks, events, cfg, cfg.sim.tEnd);
metrics.R_task           = pm.R_task;
metrics.R_time           = pm.R_time;
metrics.CRI              = pm.CRI;
metrics.throughputRecovery = pm.throughputRecovery;
metrics.meanPostCompTime = pm.meanPostCompTime;
metrics.R_time_legacy    = pm.R_time_legacy;
metrics.CRI_legacy       = pm.CRI_legacy;

% Solver timing stats
if nargin >= 5 && ~isempty(solverTimes)
    metrics.solver_ms_median = median(solverTimes);
    metrics.solver_ms_p95    = calcPrctile95(solverTimes);
    metrics.solver_ms_total  = sum(solverTimes);
else
    metrics.solver_ms_median = 0;
    metrics.solver_ms_p95    = 0;
    metrics.solver_ms_total  = 0;
end

if nargin >= 6
    metrics.screened_count = totalScreened;
else
    metrics.screened_count = 0;
end
if nargin >= 7
    metrics.displaced_count = totalDisplaced;
else
    metrics.displaced_count = 0;
end
end

function val = calcPrctile95(x)
xs = sort(x(:));
n = numel(xs);
if n == 0
    val = 0;
elseif n == 1
    val = xs(1);
else
    pos = 0.95 * n + 0.5;
    if pos <= 1
        val = xs(1);
    elseif pos >= n
        val = xs(n);
    else
        lo = floor(pos);
        hi = ceil(pos);
        frac = pos - lo;
        val = xs(lo) + frac * (xs(hi) - xs(lo));
    end
end
end
