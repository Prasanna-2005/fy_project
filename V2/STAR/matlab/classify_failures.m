function fc = classify_failures(tasks, cfg)
% CLASSIFY_FAILURES  v2-fixes: split non-completed tasks into exactly one cause.
%   impossible   : the task did not complete and, at the moment it failed
%                  (deadline-expiry tick) or at the horizon if unfinished,
%                  NO UAV in the fleet still carried its required payload.
%                  Payloads are only lost, never restored, so this means the
%                  payload type was gone fleet-wide from some attack onward.
%                  Depends only on the fleet and the attack schedule, which are
%                  identical for both algorithms on the same seed.
%   deadlineMiss : the task failed at its deadline while at least one UAV
%                  still carried the required payload.
%   unfinished   : the task was still open at the horizon while at least one
%                  UAV still carried the required payload.
%   completionRateFeasible = completed / (total - impossible).
nT = numel(tasks);
nU = numel(cfg.uav);
if isfield(cfg, 'capabilityChanges')
    cc = cfg.capabilityChanges;
else
    cc = struct('uavIndex', {}, 'capability', {}, 'changeTime', {});
end
fc.nCompleted = 0; fc.nImpossible = 0; fc.nDeadlineMiss = 0; fc.nUnfinished = 0;
for j = 1:nT
    if strcmp(tasks(j).status, 'complete')
        fc.nCompleted = fc.nCompleted + 1;
        continue;
    end
    failed = strcmp(tasks(j).status, 'failed');
    if failed && isfield(tasks, 'failTime') && ~isnan(tasks(j).failTime)
        tEval = tasks(j).failTime;
    elseif failed
        tEval = tasks(j).deadline;
    else
        tEval = cfg.sim.tEnd;
    end
    caps = cell(1, nU);
    for i = 1:nU
        caps{i} = cfg.uav(i).capabilities;
    end
    for k = 1:numel(cc)
        if tEval >= cc(k).changeTime
            i = cc(k).uavIndex;
            caps{i} = caps{i}(~strcmp(caps{i}, cc(k).capability));
        end
    end
    anyCapable = false;
    for i = 1:nU
        if all(ismember(tasks(j).requiredCap, caps{i}))
            anyCapable = true;
            break;
        end
    end
    if ~anyCapable
        fc.nImpossible = fc.nImpossible + 1;
    elseif failed
        fc.nDeadlineMiss = fc.nDeadlineMiss + 1;
    else
        fc.nUnfinished = fc.nUnfinished + 1;
    end
end
den = nT - fc.nImpossible;
if den > 0
    fc.completionRateFeasible = fc.nCompleted / den;
else
    fc.completionRateFeasible = NaN;
end
end
