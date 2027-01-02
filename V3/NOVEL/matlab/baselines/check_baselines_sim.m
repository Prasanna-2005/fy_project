% CHECK_BASELINES_SIM  Copy of baseline_sim.m that checks every returned plan (used by verify_baselines).
function result = check_baselines_sim(cfg, mode, opts)
% BASELINE_SIM  Copy of novel_sim.m whose planner call can also run the equal-compute
%   baselines and the work-counting copies. Everything outside the nested function
%   replan is unchanged.
%   mode 'novel'         novel_plan_counted (same plans as novel_plan, plus work counts)
%        'greedy-fleet'  greedy_plan_counted whole-fleet (same plans as greedy_plan)
%        'greedy'        greedy_plan_counted affected-only
%        'ms-greedy'     multistart_greedy_plan
%        'plain-lns'     plain_lns_plan
%   result.work has one entry per planner call: work units, and for the baselines the
%   matched NOVEL target and NOVEL's work split (greedy start / ejection / LNS).
% NOVEL_SIM  One mission with the NOVEL planner (greedy start + regret insertion +
%   exhaustive remove-one-and-reinsert (ejection move) + scarce-payload protection + ruin-and-recreate).
%   result = novel_sim(cfg)                 NOVEL planner (default)
%   result = novel_sim(cfg, 'novel', opts)  opts overrides novel_params defaults
%   mode 'greedy-fleet'  whole-fleet greedy inside this same engine (reference)
%        'greedy'        affected-only greedy inside this same engine
%
%   Copied from GREEDY/matlab/greedy_sim.m. The ONLY change is the planner call
%   in the nested function replan (and the extra opts argument): same start,
%   arrivals, failure trigger, deadlines, physics, trace and metrics.
%   verify_novel checks that mode 'greedy-fleet' gives exactly greedy_sim's results.
%   Needs BDTR/matlab or STAR/matlab on the path for the shared physics
%   (move_fleet_step and helpers), and GREEDY/matlab for greedy_plan.

addpath(fullfile(fileparts(mfilename('fullpath')), '..', '..', '..', 'shared', 'metrics'));

if nargin < 2 || isempty(mode), mode = 'novel'; end
if nargin < 3 || isempty(opts), opts = struct(); end
assert(ismember(mode, {'novel', 'greedy', 'greedy-fleet', 'ms-greedy', 'plain-lns'}), 'baseline_sim:mode', 'Unknown mode "%s".', mode);
every = 0;
if isfield(cfg, 'replanEverySec') && ~isempty(cfg.replanEverySec), every = cfg.replanEverySec; end
onRelease = isfield(cfg, 'replanOnRelease') && ~isempty(cfg.replanOnRelease) && logical(cfg.replanOnRelease);
assert(every == 0 || ~strcmp(mode, 'greedy'), 'novel_sim:periodic', ...
    'Periodic replanning needs mode "novel" or "greedy-fleet".');

initMode = 'priority';
if isfield(cfg, 'initMode') && ~isempty(cfg.initMode)
    initMode = lower(char(cfg.initMode));
end
if ~strcmp(initMode, 'priority') && ~strcmp(initMode, 'deadline')
    error('sim:unknownInitMode', 'Expected cfg.initMode "priority" or "deadline", got "%s".', initMode);
end

uavs  = makeFleet(cfg);
tasks = makeTaskSet(cfg);

events = struct('time', {}, 'taskIdx', {}, 'oldUAV', {}, 'newUAV', {}, 'trigger', {}, 'reason', {});
overload_counter('reset'); % logging only

% Opt-in demo trace (cfg.logTrace). Off by default; does not affect decisions.
traceOn = isfield(cfg, 'logTrace') && ~isempty(cfg.logTrace) && logical(cfg.logTrace);
trace = [];
if traceOn
    addpath(fullfile(fileparts(mfilename('fullpath')), '..', '..', '..', 'demo', 'matlab'), '-end');
end

solverTimes = [];  % milliseconds per PLAN call
workTotal = []; workTarget = []; workNovelG = []; workNovelD = []; workNovelL = []; workStarts = [];
totalScreened = 0;
totalDisplaced = 0;

% ---- Initial allocation at t=0 ----
initTasks = find([tasks.releaseTime] <= 0);
pendingTasks = find([tasks.releaseTime] > 0);
for pIdx = pendingTasks
    tasks(pIdx).status = 'pending';
end

if ~isempty(initTasks)
    % same greedy t=0 allocation as BDTR (see cfg.initMode)
    [uavs, tasks, ev0] = bdtrInitialAllocation(uavs, tasks, initTasks, initMode);
    events = [events, ev0];
end

for t = 0:cfg.sim.dt:cfg.sim.tEnd

    % ---- Dynamic Midway Task Release ----
    % all tasks released on this tick are assigned together with
    % BDTR's initial-allocation rule (highest priority first by default, or
    % earliest deadline first for cfg.initMode 'deadline'; index tie-break;
    % capable UAV with the shortest queue). Same rule in BDTR and STAR.
    releasedNow = find(strcmp({tasks.status}, 'pending') & [tasks.releaseTime] <= t);
    if ~isempty(releasedNow)
        if strcmp(initMode, 'deadline')
            relDead = [tasks(releasedNow).deadline];
            [~, relOrd] = sortrows([relDead(:), releasedNow(:)]);
        else
            relPri = [tasks(releasedNow).priority];
            [~, relOrd] = sortrows([-relPri(:), releasedNow(:)]);
        end
        releasedNow = releasedNow(relOrd);
    end
    for j = releasedNow
                [uavs, tasks, evRel] = bdtrAssignSingleTask(uavs, tasks, j, t);
                events = [events, evRel]; %#ok<AGROW>
    end
    % ---- Optional release trigger (off by default): replan the fleet right
    % after the tasks released on this tick were assigned by the rule above ----
    releasedReplan = onRelease && ~isempty(releasedNow) && t > 0;

    [uavs, justChanged, degradedUAVs, degradedCaps] = fireCapabilityChanges(uavs, cfg, t);

    % ---- Reactive trigger: on the tick capability loss lands ----
    replanned = false;
    if justChanged
        replanned = true;
        for dIdx = 1:numel(degradedUAVs)
            u_fail = degradedUAVs(dIdx);
            events(end+1) = struct('time', t, 'taskIdx', 0, 'oldUAV', 0, 'newUAV', u_fail, ...
                'trigger', 'degradation', 'reason', degradedCaps{dIdx}); %#ok<AGROW>

            prevUAV = [tasks.assignedUAV];
            [uavs, tasks, U_displaced, evDisp] = displaceInfeasible(uavs, tasks, u_fail, t);
            events = [events, evDisp]; %#ok<AGROW>
            replan(U_displaced, u_fail);
        end
    end

    % ---- Optional periodic replanning (off by default) ----
    if releasedReplan && ~replanned
        replanned = true;
        prevUAV = [tasks.assignedUAV];
        replan([], []);
    end

    if every > 0 && t > 0 && mod(t, every) == 0 && ~replanned
        prevUAV = [tasks.assignedUAV];
        replan([], []);
    end

    % ---- Deadline expiry sweep: fail any unfinished task whose deadline has passed ----
    for j = 1:numel(tasks)
        if ~strcmp(tasks(j).status, 'complete') && ~strcmp(tasks(j).status, 'failed') && ~strcmp(tasks(j).status, 'pending')
            if t >= tasks(j).deadline
                tasks(j).status = 'failed';
                tasks(j).failTime = t; % records when the task expired (not used by classify_failures)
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

    if traceOn
        trace = demo_trace_append(trace, t, uavs, tasks);
    end
end

result.uavs     = uavs;
result.tasks    = tasks;
result.events   = events;
result.metrics  = computeMissionMetrics(uavs, tasks, events, cfg, solverTimes, totalScreened, totalDisplaced);
result.strategy = mode;
result.solverTimes = solverTimes;
result.work = struct('total', workTotal, 'target', workTarget, 'novelGreedy', workNovelG, ...
    'novelDrop', workNovelD, 'novelLns', workNovelL, 'starts', workStarts);
if traceOn
    result.trace = trace;
end

    function replan(U_displaced, u_fail)
        % Displaced tasks plus tasks that did not fit at an earlier replan.
        lockedBefore = zeros(1, numel(uavs));
        for ii = 1:numel(uavs)
            q = reshape(uavs(ii).queue, 1, []); a = uavs(ii).assignedTask;
            if a > 0 && ~isempty(q) && q(1) == a && isfield(tasks, 'onStationUAV') && ~isempty(tasks(a).onStationUAV) && tasks(a).onStationUAV == ii && ~isnan(tasks(a).arrivalTime)
                lockedBefore(ii) = a;
            end
        end
        waiting = find(strcmp({tasks.status}, 'unassigned') & [tasks.releaseTime] <= t & [tasks.deadline] > t);
        U_in = unique([U_displaced(:)', waiting(:)']);
        switch mode
            case 'novel',        [uavs, tasks, pLog] = novel_plan_counted(uavs, tasks, U_in, t, cfg, opts);
            case 'ms-greedy',    [uavs, tasks, pLog] = multistart_greedy_plan(uavs, tasks, U_in, t, cfg, opts);
            case 'plain-lns',    [uavs, tasks, pLog] = plain_lns_plan(uavs, tasks, U_in, t, cfg, opts);
            otherwise,           [uavs, tasks, pLog] = greedy_plan_counted(uavs, tasks, U_in, t, cfg, strcmp(mode, 'greedy-fleet'));
        end
        if isfield(pLog, 'work')
            workTotal(end+1) = pLog.work.total;
            if isfield(pLog.work, 'target'), workTarget(end+1) = pLog.work.target; else, workTarget(end+1) = NaN; end
            if isfield(pLog.work, 'greedy'), workNovelG(end+1) = pLog.work.greedy; workNovelD(end+1) = pLog.work.drop; workNovelL(end+1) = pLog.work.lns;
            else, workNovelG(end+1) = pLog.work.novelGreedy; workNovelD(end+1) = pLog.work.novelDrop; workNovelL(end+1) = pLog.work.novelLns; end
            if isfield(pLog.work, 'starts'), workStarts(end+1) = pLog.work.starts; else, workStarts(end+1) = NaN; end
        else
            workTotal(end+1) = pLog.workUnits; workTarget(end+1) = NaN;   % greedy_plan_counted
            workNovelG(end+1) = NaN; workNovelD(end+1) = NaN; workNovelL(end+1) = NaN; workStarts(end+1) = NaN;
        end
        % ---- validity check of the returned queues ----
        global CHECK_STATS
        CHECK_STATS.calls = CHECK_STATS.calls + 1;
        dt = cfg.sim.dt; nU = numel(uavs);
        execT = ceil([tasks.execTime] / dt) * dt;
        lastOk = ceil([tasks.deadline] / dt) * dt - dt;
        loc = vertcat(tasks.location);
        seen = [];
        for ii = 1:nU
            q = reshape(uavs(ii).queue, 1, []);
            if ~isempty(q) && uavs(ii).assignedTask ~= q(1), CHECK_STATS.bad = CHECK_STATS.bad + 1; end
            if isempty(q) && uavs(ii).assignedTask ~= 0, CHECK_STATS.bad = CHECK_STATS.bad + 1; end
            lk = lockedBefore(ii);
            if lk > 0 && (isempty(q) || q(1) ~= lk), CHECK_STATS.lockMoved = CHECK_STATS.lockMoved + 1; end
            qq = q; t0 = t; pos = uavs(ii).position; locked = false;
            if lk > 0 && ~isempty(qq) && qq(1) == lk
                locked = true; qq(1) = []; t0 = max(t, tasks(lk).arrivalTime + execT(lk)); pos = tasks(lk).location;
            end
            seen = [seen, q]; %#ok<AGROW>
            for kk = qq
                if ~all(ismember(tasks(kk).requiredCap, uavs(ii).capabilities)), CHECK_STATS.incapable = CHECK_STATS.incapable + 1; end
                if tasks(kk).assignedUAV ~= ii, CHECK_STATS.bad = CHECK_STATS.bad + 1; end
            end
            if ~isempty(qq)
                pts = [pos; loc(qq, :)];
                legs = ceil(sqrt(sum(diff(pts, 1, 1).^2, 2))' / (uavs(ii).speed * dt)) * dt;
                if ~locked, legs(1) = max(0, legs(1) - dt); end
                C = t0 + cumsum(legs + execT(qq));
                CHECK_STATS.late = CHECK_STATS.late + sum(C > lastOk(qq));
            end
        end
        if numel(unique(seen)) ~= numel(seen), CHECK_STATS.dup = CHECK_STATS.dup + 1; end
        if isfield(pLog, 'work') && isstruct(pLog.work) && isfield(pLog.work, 'target')
            CHECK_STATS.work = CHECK_STATS.work + pLog.work.total;
            CHECK_STATS.target = CHECK_STATS.target + pLog.work.target;
            CHECK_STATS.minRatio = min(CHECK_STATS.minRatio, pLog.work.total / max(pLog.work.target, 1));
        end
        solverTimes(end+1) = pLog.elapsed_ms;
        totalScreened = totalScreened + pLog.screened_count;
        totalDisplaced = totalDisplaced + pLog.displaced_count;
        events = logPlanEvents(events, tasks, prevUAV, pLog, t, U_displaced);
    end
end

%% ======================= EVENT LOGGING =======================

function events = logPlanEvents(events, tasks, prevUAV, pLog, t, displacedFromFail)
screenedIds = [];
if isfield(pLog, 'screened') && ~isempty(pLog.screened)
    screenedIds = [pLog.screened.taskIdx];
    for si = 1:numel(pLog.screened)
        s = pLog.screened(si);
        events(end+1) = struct('time', t, 'taskIdx', s.taskIdx, ...
            'oldUAV', s.fromUAV, 'newUAV', 0, ...
            'trigger', 'screen', 'reason', 'Replan-Screen'); %#ok<AGROW>
    end
end

for k = 1:numel(tasks)
    if strcmp(tasks(k).status, 'complete') || strcmp(tasks(k).status, 'failed') || strcmp(tasks(k).status, 'pending')
        continue;
    end
    oldU = prevUAV(k);
    newU = tasks(k).assignedUAV;
    wasScreened = any(screenedIds == k);

    if newU > 0 && (newU ~= oldU || wasScreened)
        events(end+1) = struct('time', t, 'taskIdx', k, ...
            'oldUAV', oldU, 'newUAV', newU, ...
            'trigger', 'reactive', 'reason', 'Replan-Move'); %#ok<AGROW>
    elseif newU == 0 && oldU > 0 && ~wasScreened && ~any(displacedFromFail == k)
        events(end+1) = struct('time', t, 'taskIdx', k, ...
            'oldUAV', oldU, 'newUAV', 0, ...
            'trigger', 'reactive', 'reason', 'Replan-Displace'); %#ok<AGROW>
    end
end
end

%% ======================= TASKS THAT LOST THEIR PAYLOAD =======================

function [uavs, tasks, U_displaced, evDisp] = displaceInfeasible(uavs, tasks, u_fail, t)
% Mirror BDTR's Phase 1: remove infeasible tasks from u_fail's queue.
% Returns them in U_displaced for the planner.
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

%% ======================= SHARED START AND ARRIVALS (BDTR'S RULE) =======================

function [uavs, tasks, ev0] = bdtrInitialAllocation(uavs, tasks, taskIndices, initMode)
% Exact copy of BDTR's initial allocation.
if nargin < 3 || isempty(taskIndices)
    taskIndices = 1:numel(tasks);
end
ev0 = struct('time', {}, 'taskIdx', {}, 'oldUAV', {}, 'newUAV', {}, 'trigger', {}, 'reason', {});

if nargin < 4 || isempty(initMode)
    initMode = 'priority';
end
if strcmp(initMode, 'deadline')
    subDeadlines = [tasks(taskIndices).deadline];
    [~, ord] = sortrows([subDeadlines(:), taskIndices(:)]);
else
    subPriorities = [tasks(taskIndices).priority];
    [~, ord] = sortrows([-subPriorities(:), taskIndices(:)]);
end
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
    'completeTime',NaN, 'arrivalTime',NaN, 'releaseTime',0, 'failTime',NaN), 1, n);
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

% overload logging
oc = overload_counter('get');
metrics.overloadExecSteps   = oc(1);
metrics.overloadUavSteps    = oc(2);
metrics.overloadActivations = oc(3);

% failure-cause split using the shared data-only definition
fc = classify_failures(tasks, cfg);
metrics.nCompleted             = fc.nCompleted;
metrics.nImpossible            = fc.nImpossible;
metrics.nDeadlineMiss          = fc.nDeadlineMiss;
metrics.nUnfinished            = fc.nUnfinished;
metrics.completionRateFeasible = fc.completionRateFeasible;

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
