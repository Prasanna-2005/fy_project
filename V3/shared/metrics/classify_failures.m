function fc = classify_failures(tasks, cfg)
% CLASSIFY_FAILURES  Split tasks into completed, data-only impossible,
%   deadline-miss, and unfinished counts, and compute completionRateFeasible.
%
%   A task is classified as IMPOSSIBLE purely from the scenario data (cfg):
%   no UAV that initially carries all required payloads can reach the task
%   (travelling directly from its t=0 position at its speed) and finish
%   execution after task release, strictly before the task's deadline,
%   strictly before that UAV loses any required payload, and by cfg.sim.tEnd.
%
%   Because this depends ONLY on cfg (not on either algorithm's schedule or
%   failure times), nImpossible and the feasible denominator (nT - nImpossible)
%   are identical for BDTR and STAR on every seed.
%
%   deadlineMiss : feasible task whose status is 'failed'.
%   unfinished   : feasible task still open at the horizon.
%   completionRateFeasible = nCompleted / (nT - nImpossible).
%
%   "Impossible" is an optimistic (generous) bound: it asks whether any drone carrying the
%   required payload could finish the task if it had nothing else to do, flying straight from
%   its t=0 position and ignoring queues and other tasks. Only clearly hopeless tasks are
%   excluded, so the feasible denominator is as large as possible. Feasible completion
%   therefore means completion over tasks that were not provably impossible, not completion
%   over truly achievable tasks. This definition is identical for both algorithms, and raw
%   completion remains the headline metric.

nT = numel(tasks);
nU = numel(cfg.uav);
dt = 1;
if isfield(cfg, 'sim') && isfield(cfg.sim, 'dt') && ~isempty(cfg.sim.dt)
    dt = cfg.sim.dt;
end
tEnd = Inf;
if isfield(cfg, 'sim') && isfield(cfg.sim, 'tEnd') && ~isempty(cfg.sim.tEnd)
    tEnd = cfg.sim.tEnd;
end

if isfield(cfg, 'capabilityChanges') && ~isempty(cfg.capabilityChanges)
    cc = cfg.capabilityChanges;
elseif isfield(cfg, 'capabilityChange') && ~isempty(cfg.capabilityChange)
    cc = cfg.capabilityChange;
else
    cc = struct('uavIndex', {}, 'capability', {}, 'changeTime', {});
end

useCfgTasks = isfield(cfg, 'task') && numel(cfg.task) == nT;
isImp = false(1, nT);

for j = 1:nT
    if useCfgTasks
        tj = cfg.task(j);
    else
        tj = tasks(j);
    end
    req = tj.requiredCap;
    if isfield(tj, 'releaseTime') && ~isempty(tj.releaseTime)
        rel = tj.releaseTime;
    else
        rel = 0;
    end
    dl  = tj.deadline;
    ex  = tj.execTime;
    loc = tj.location;

    if dt > 0
        tRel    = max(0, ceil((rel - 1e-12) / dt) * dt);
        exTicks = ceil((ex - 1e-12) / dt) * dt;
    else
        tRel    = max(0, rel);
        exTicks = ex;
    end

    canAny = false;
    for i = 1:nU
        if ~all(ismember(req, cfg.uav(i).capabilities))
            continue;
        end
        tLoss = Inf;
        for k = 1:numel(cc)
            if cc(k).uavIndex == i && any(strcmp(req, cc(k).capability))
                if cc(k).changeTime < tLoss
                    tLoss = cc(k).changeTime;
                end
            end
        end
        d0 = norm(loc - cfg.uav(i).position);
        v  = cfg.uav(i).speed;
        if dt > 0
            if d0 <= 1e-6
                tReach = 0;
            else
                tReach = max(0, ceil((d0 - 1e-6) / (v * dt)) - 1) * dt;
            end
        else
            tReach = d0 / v;
        end
        tFinish = max(tRel, tReach) + exTicks;
        if tFinish < dl && tFinish < tLoss && tFinish <= tEnd
            canAny = true;
            break;
        end
    end
    isImp(j) = ~canAny;
end

isComplete = strcmp({tasks.status}, 'complete');
if any(isComplete & isImp)
    badIdx = find(isComplete & isImp, 1);
    error('classify_failures:completedImpossible', ...
        'Task %d was completed but classified as data-only impossible.', badIdx);
end
isFailed = strcmp({tasks.status}, 'failed') & ~isImp;
isUnfin  = ~isComplete & ~isFailed & ~isImp;

fc.nCompleted    = sum(isComplete);
fc.nImpossible   = sum(isImp);
fc.nDeadlineMiss = sum(isFailed);
fc.nUnfinished   = sum(isUnfin);
fc.isImpossible  = isImp;

den = nT - fc.nImpossible;
if den > 0
    fc.completionRateFeasible = fc.nCompleted / den;
else
    fc.completionRateFeasible = NaN;
end
end
