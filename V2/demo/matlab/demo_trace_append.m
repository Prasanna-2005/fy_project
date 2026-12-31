function trace = demo_trace_append(trace, t, uavs, tasks)
% DEMO_TRACE_APPEND  Record a read-only snapshot after one simulation tick.
%   Called only when cfg.logTrace is true. Does not modify uavs or tasks.

nU = numel(uavs);
nT = numel(tasks);

if isempty(trace)
    trace = struct();
    trace.n = 0;
    trace.t = [];
    trace.pos = {};
    trace.queue = {};
    trace.assigned = {};
    trace.caps = {};
    trace.status = {};
    trace.taskUAV = {};
    trace.arrival = {};
    trace.onStation = {};
end

k = trace.n + 1;
trace.n = k;
trace.t(k) = t;

pos = zeros(nU, 3);
assigned = zeros(1, nU);
queue = cell(1, nU);
caps = cell(1, nU);
for i = 1:nU
    pos(i, :) = uavs(i).position;
    assigned(i) = uavs(i).assignedTask;
    queue{i} = uavs(i).queue(:)';
    caps{i} = uavs(i).capabilities;
end
trace.pos{k} = pos;
trace.queue{k} = queue;
trace.assigned{k} = assigned;
trace.caps{k} = caps;

status = cell(1, nT);
taskUAV = zeros(1, nT);
arrival = nan(1, nT);
onStation = zeros(1, nT);
for j = 1:nT
    status{j} = tasks(j).status;
    taskUAV(j) = tasks(j).assignedUAV;
    if isfield(tasks, 'arrivalTime')
        arrival(j) = tasks(j).arrivalTime;
    end
    if isfield(tasks, 'onStationUAV') && ~isempty(tasks(j).onStationUAV)
        onStation(j) = tasks(j).onStationUAV;
    end
end
trace.status{k} = status;
trace.taskUAV{k} = taskUAV;
trace.arrival{k} = arrival;
trace.onStation{k} = onStation;
end
