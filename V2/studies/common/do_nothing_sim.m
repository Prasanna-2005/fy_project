function result = do_nothing_sim(cfg)
% DO_NOTHING_SIM  Reference run with no reallocation after a payload failure.
%   Needed for the BDTR paper's "Throughput Recovery" (compared with a
%   do-nothing baseline, Fig. 6b). Same start, arrivals, deadlines and physics
%   as V2/BDTR/matlab/sim.m, which must be on the path for move_fleet_step.
%   When a payload fails, tasks that need it are dropped from that UAV's queue
%   and never reassigned; the UAV continues with the tasks it can still do.
%   With no failures this must equal BDTR exactly (checked by the studies).

nU = numel(cfg.uav);
nT = numel(cfg.task);

uavs = repmat(struct('name', '', 'position', [0 0 0], 'capabilities', {{}}, ...
    'speed', 0, 'assignedTask', 0, 'queue', []), 1, nU);
for i = 1:nU
    uavs(i).name = cfg.uav(i).name;
    uavs(i).position = cfg.uav(i).position;
    uavs(i).capabilities = cfg.uav(i).capabilities;
    uavs(i).speed = cfg.uav(i).speed;
end

tasks = repmat(struct('name', '', 'location', [0 0 0], 'requiredCap', {{}}, ...
    'execTime', 0, 'priority', 1, 'deadline', Inf, 'assignedUAV', 0, ...
    'status', 'pending', 'atriskReason', '', 'completeTime', NaN, ...
    'arrivalTime', NaN, 'releaseTime', 0, 'failTime', NaN), 1, nT);
copyFields = {'name', 'location', 'requiredCap', 'execTime', 'priority', 'deadline', 'releaseTime'};
for j = 1:nT
    for f = 1:numel(copyFields)
        tasks(j).(copyFields{f}) = cfg.task(j).(copyFields{f});
    end
end

events = struct('time', {}, 'taskIdx', {}, 'oldUAV', {}, 'newUAV', {}, 'trigger', {}, 'reason', {});
overload_counter('reset');
trace = [];

for t = 0:cfg.sim.dt:cfg.sim.tEnd
    % Arrivals: highest priority first, capable UAV with the shortest queue.
    rel = find(strcmp({tasks.status}, 'pending') & [tasks.releaseTime] <= t);
    [~, ord] = sortrows([-reshape([tasks(rel).priority], [], 1), rel(:)]);
    for k = rel(ord)
        cand = find(arrayfun(@(u) all(ismember(tasks(k).requiredCap, u.capabilities)), uavs));
        if isempty(cand)
            tasks(k).status = 'atrisk';
            continue;
        end
        [~, m] = min(arrayfun(@(u) numel(u.queue), uavs(cand)));  % first = lowest index
        uavs(cand(m)).queue(end + 1) = k;
        tasks(k).assignedUAV = cand(m);
        tasks(k).status = 'assigned';
        if uavs(cand(m)).assignedTask == 0
            uavs(cand(m)).assignedTask = k;
        end
        events(end + 1) = struct('time', t, 'taskIdx', k, 'oldUAV', 0, ...
            'newUAV', cand(m), 'trigger', 'initial', 'reason', 'Arrival'); %#ok<AGROW>
    end

    % Payload failures: drop invalid tasks, no reassignment.
    for c = 1:numel(cfg.capabilityChanges)
        cc = cfg.capabilityChanges(c);
        i = cc.uavIndex;
        if t < cc.changeTime || ~ismember(cc.capability, uavs(i).capabilities)
            continue;
        end
        uavs(i).capabilities = setdiff(uavs(i).capabilities, {cc.capability}, 'stable');
        events(end + 1) = struct('time', t, 'taskIdx', 0, 'oldUAV', 0, ...
            'newUAV', i, 'trigger', 'degradation', 'reason', cc.capability); %#ok<AGROW>
        for k = uavs(i).queue
            if ~all(ismember(tasks(k).requiredCap, uavs(i).capabilities))
                tasks(k).status = 'atrisk';
                tasks(k).arrivalTime = NaN;
                [uavs, tasks] = dropTask(uavs, tasks, i, k);
            end
        end
    end

    % Deadline sweep, same rule as BDTR and STAR.
    for j = 1:nT
        if ismember(tasks(j).status, {'assigned', 'atrisk'}) && t >= tasks(j).deadline
            tasks(j).status = 'failed';
            tasks(j).failTime = t;
            if tasks(j).assignedUAV > 0
                [uavs, tasks] = dropTask(uavs, tasks, tasks(j).assignedUAV, j);
            end
        end
    end

    [uavs, tasks] = move_fleet_step(uavs, tasks, t, cfg.sim.dt, cfg);
    trace = demo_trace_append(trace, t, uavs, tasks);
end

result = struct('uavs', uavs, 'tasks', tasks, 'events', events, 'trace', trace);
end

function [uavs, tasks] = dropTask(uavs, tasks, i, k)
uavs(i).queue = uavs(i).queue(uavs(i).queue ~= k);
tasks(k).assignedUAV = 0;
if uavs(i).assignedTask == k
    uavs(i).assignedTask = 0;
    if ~isempty(uavs(i).queue)
        uavs(i).assignedTask = uavs(i).queue(1);
    end
end
end
