function logOut = demo_run(cfg, method)
% DEMO_RUN  Run BDTR and/or STAR with tracing on and return a replay log.
%   method: 'bdtr', 'star', or 'both'; also 'novel' (NOVEL planner) and
%   'greedy-fleet' (whole-fleet greedy), both through NOVEL/matlab/novel_sim.

if nargin < 2 || isempty(method)
    method = 'both';
end
method = lower(char(string(method)));
if ~ismember(method, {'bdtr', 'star', 'both', 'novel', 'greedy-fleet'})
    error('demo_run:badMethod', 'method must be bdtr, star, both, novel, or greedy-fleet.');
end

thisDir = fileparts(mfilename('fullpath'));
v2Dir = fileparts(fileparts(thisDir));
bdtrDir = fullfile(v2Dir, 'BDTR', 'matlab');
starDir = fullfile(v2Dir, 'STAR', 'matlab');
metricsDir = fullfile(v2Dir, 'shared', 'metrics');
addpath(thisDir);
addpath(metricsDir);

cfg.logTrace = true;

w1 = warning('off', 'MATLAB:dispatcher:nameConflict');
w2 = warning('off', 'MATLAB:dispatcher:shadowedByFile');
w3 = warning('off', 'MATLAB:mpath:nameNonexistentOrNotADirectory');
cleanupWarn = onCleanup(@() restoreDemoWarnings(w1, w2, w3)); %#ok<NASGU>

logOut = struct();
logOut.version = 1;
logOut.method = method;
logOut.scenario = scenarioSummary(cfg);
logOut.runs = struct();

if strcmp(method, 'bdtr') || strcmp(method, 'both')
    logOut.runs.bdtr = runOne(cfg, 'bdtr', bdtrDir, starDir);
end
if strcmp(method, 'star') || strcmp(method, 'both')
    logOut.runs.star = runOne(cfg, 'star', bdtrDir, starDir);
end
if strcmp(method, 'novel')
    logOut.runs.novel = runOne(cfg, 'novel', bdtrDir, starDir);
end
if strcmp(method, 'greedy-fleet')
    logOut.runs.greedyFleet = runOne(cfg, 'greedy-fleet', bdtrDir, starDir);
end
end

function runLog = runOne(cfg, which, bdtrDir, starDir)
if strcmp(which, 'bdtr')
    if contains(path, starDir)
        rmpath(starDir);
    end
    addpath(bdtrDir);
    clear sim;
    result = sim(cfg, 'bdtr');
    label = 'BDTR';
elseif strcmp(which, 'novel') || strcmp(which, 'greedy-fleet')
    % Same result struct as sim (uavs, tasks, events, metrics, trace): novel_sim is
    % a copy of greedy_sim, which is a copy of STAR's sim.
    v3Dir = fileparts(fileparts(bdtrDir));   % bdtrDir = V3/BDTR/matlab
    addpath(bdtrDir);   % shared physics (move_fleet_step and helpers)
    addpath(fullfile(v3Dir, 'GREEDY', 'matlab'), fullfile(v3Dir, 'NOVEL', 'matlab'));
    if strcmp(which, 'novel')
        cfg.novelSeed = 1;
        if isfield(cfg, 'demoSeed') && ~isempty(cfg.demoSeed), cfg.novelSeed = cfg.demoSeed; end
        result = novel_sim(cfg, 'novel');
        label = 'NOVEL';
    else
        result = novel_sim(cfg, 'greedy-fleet');
        label = 'GREEDY-FLEET';
    end
else
    if contains(path, bdtrDir)
        rmpath(bdtrDir);
    end
    addpath(starDir);
    clear sim;
    result = sim(cfg, 'star-realloc');
    label = 'STAR';
end

fc = classify_failures(result.tasks, cfg);
runLog = struct();
runLog.algorithm = label;
runLog.metrics = metricsForJson(result.metrics);
runLog.impossible = fc.isImpossible;
runLog.frames = framesFromTrace(result.trace, cfg, result.tasks, fc.isImpossible);
runLog.events = eventsFromResult(result, cfg, fc.isImpossible);
runLog.demoCounts = demoCountsFromEvents(runLog.events);
runLog.finalTasks = finalTaskSummary(result.tasks, fc.isImpossible);
end

function frames = framesFromTrace(trace, cfg, tasks, isImp)
nF = trace.n;
nU = numel(cfg.uav);
nT = numel(cfg.task);
frames = repmat(struct( ...
    't', 0, ...
    'ux', zeros(1, nU), 'uy', zeros(1, nU), 'uz', zeros(1, nU), ...
    'us', {{}}, 'uq', {{}}, 'uc', {{}}, 'ua', zeros(1, nU), ...
    'ts', {{}}, 'tu', zeros(1, nT), 'tv', {{}}), 1, nF);

taskLoc = zeros(nT, 3);
for j = 1:nT
    taskLoc(j, :) = cfg.task(j).location;
end

for k = 1:nF
    t = trace.t(k);
    pos = trace.pos{k};
    assigned = trace.assigned{k};
    queues = trace.queue{k};
    caps = trace.caps{k};
    status = trace.status{k};
    taskUAV = trace.taskUAV{k};
    arrival = trace.arrival{k};
    onStation = trace.onStation{k};

    us = cell(1, nU);
    uq = cell(1, nU);
    uc = cell(1, nU);
    for i = 1:nU
        uq{i} = queues{i};
        uc{i} = caps{i};
        us{i} = droneState(pos(i, :), assigned(i), status, taskLoc, arrival, onStation, i, caps{i}, cfg);
    end

    ts = status;
    tv = cell(1, nT);
    for j = 1:nT
        tv{j} = visualTaskState(status{j}, isImp(j), t, cfg.task(j).releaseTime, ...
            taskUAV(j), onStation(j), arrival(j));
    end

    frames(k).t = t;
    frames(k).ux = pos(:, 1)';
    frames(k).uy = pos(:, 2)';
    frames(k).uz = pos(:, 3)';
    frames(k).us = us;
    frames(k).uq = uq;
    frames(k).uc = uc;
    frames(k).ua = assigned;
    frames(k).ts = ts;
    frames(k).tu = taskUAV;
    frames(k).tv = tv;
end
end

function s = droneState(pos, assignedTask, status, taskLoc, arrival, onStation, uavIdx, caps, cfg)
if assignedTask <= 0
    s = 'idle';
    return;
end
j = assignedTask;
if j > numel(status)
    s = 'idle';
    return;
end
req = cfg.task(j).requiredCap;
capable = all(ismember(req, caps));
atSite = norm(pos - taskLoc(j, :)) < 1e-6;
working = atSite && capable && onStation(j) == uavIdx && ~isnan(arrival(j)) ...
    && ~strcmp(status{j}, 'complete') && ~strcmp(status{j}, 'failed');
if working
    s = 'executing';
else
    s = 'flying';
end
end

function v = visualTaskState(status, isImp, t, releaseTime, taskUAV, onStation, arrival)
if strcmp(status, 'pending') || t < releaseTime
    v = 'waiting';
    return;
end
if strcmp(status, 'complete')
    v = 'done';
    return;
end
if strcmp(status, 'failed')
    if isImp
        v = 'impossible';
    else
        v = 'missed';
    end
    return;
end
if isImp && (strcmp(status, 'atrisk') || strcmp(status, 'unassigned'))
    v = 'impossible';
    return;
end
if onStation > 0 && ~isnan(arrival)
    v = 'in_progress';
    return;
end
if taskUAV > 0 || strcmp(status, 'assigned')
    v = 'assigned';
    return;
end
v = 'waiting';
end

function events = eventsFromResult(result, cfg, isImp)
events = struct('t', {}, 'type', {}, 'task', {}, 'uav', {}, 'from', {}, 'to', {}, ...
    'payload', {}, 'reason', {}, 'text', {}, 'realloc', {});

nT = numel(result.tasks);
released = false(1, nT);
started = false(1, nT);
completed = false(1, nT);
missed = false(1, nT);
impossibleNoted = false(1, nT);

% Initial / assignment / reassignment / payload-loss from sim events
simEv = result.events;
for e = 1:numel(simEv)
    ev = simEv(e);
    if strcmp(ev.trigger, 'degradation')
        payload = ev.reason;
        uav = ev.newUAV;
        events(end+1) = makeEvent(ev.time, 'payload_lost', 0, uav, 0, 0, payload, ...
            'PAYLOAD_FAIL', sprintf('t=%gs: drone %d lost %s', ev.time, uav, payload), false); %#ok<AGROW>
        continue;
    end
    if ev.taskIdx <= 0
        continue;
    end
    if strcmp(ev.trigger, 'screen')
        continue;
    end
    k = ev.taskIdx;
    isRealloc = strcmp(ev.trigger, 'reactive') || strcmp(ev.trigger, 'reactive-preempt');
    if strcmp(ev.trigger, 'initial') || (isRealloc && ev.oldUAV == 0 && ev.newUAV > 0)
        if ~released(k)
            events(end+1) = makeEvent(ev.time, 'released', k, ev.newUAV, 0, ev.newUAV, '', ...
                ev.reason, sprintf('t=%gs: task %d released', ev.time, k), false); %#ok<AGROW>
            released(k) = true;
        end
        events(end+1) = makeEvent(ev.time, 'assigned', k, ev.newUAV, 0, ev.newUAV, '', ...
            ev.reason, sprintf('t=%gs: task %d assigned to drone %d', ev.time, k, ev.newUAV), isRealloc); %#ok<AGROW>
    elseif ev.oldUAV ~= ev.newUAV
        events(end+1) = makeEvent(ev.time, 'reassigned', k, ev.newUAV, ev.oldUAV, ev.newUAV, '', ...
            ev.reason, reassignText(ev, result.strategy), isRealloc); %#ok<AGROW>
    end
end

trace = result.trace;
prevStatus = repmat({'unassigned'}, 1, nT);
prevOn = zeros(1, nT);
for k = 1:trace.n
    t = trace.t(k);
    status = trace.status{k};
    onStation = trace.onStation{k};
    taskUAV = trace.taskUAV{k};
    for j = 1:nT
        if ~released(j) && ~strcmp(status{j}, 'pending') && cfg.task(j).releaseTime <= t
            events(end+1) = makeEvent(t, 'released', j, taskUAV(j), 0, taskUAV(j), '', ...
                'release', sprintf('t=%gs: task %d released', t, j), false); %#ok<AGROW>
            released(j) = true;
            if isImp(j) && ~impossibleNoted(j)
                events(end+1) = makeEvent(t, 'impossible', j, 0, 0, 0, '', ...
                    'data-only', sprintf('t=%gs: task %d is impossible', t, j), false); %#ok<AGROW>
                impossibleNoted(j) = true;
            end
        end
        if ~started(j) && onStation(j) > 0 && prevOn(j) == 0 && ~strcmp(status{j}, 'complete')
            events(end+1) = makeEvent(t, 'started', j, onStation(j), 0, onStation(j), '', ...
                'on-station', sprintf('t=%gs: drone %d started task %d', t, onStation(j), j), false); %#ok<AGROW>
            started(j) = true;
        end
        if ~completed(j) && strcmp(status{j}, 'complete') && ~strcmp(prevStatus{j}, 'complete')
            events(end+1) = makeEvent(t, 'completed', j, taskUAV(j), 0, taskUAV(j), '', ...
                'complete', sprintf('t=%gs: task %d completed', t, j), false); %#ok<AGROW>
            completed(j) = true;
        end
        if ~missed(j) && strcmp(status{j}, 'failed') && ~strcmp(prevStatus{j}, 'failed')
            if isImp(j)
                if ~impossibleNoted(j)
                    events(end+1) = makeEvent(t, 'impossible', j, 0, 0, 0, '', ...
                        'data-only', sprintf('t=%gs: task %d is impossible', t, j), false); %#ok<AGROW>
                    impossibleNoted(j) = true;
                end
            else
                events(end+1) = makeEvent(t, 'deadline_missed', j, taskUAV(j), 0, 0, '', ...
                    'deadline', sprintf('t=%gs: task %d missed its deadline', t, j), false); %#ok<AGROW>
            end
            missed(j) = true;
        end
        prevStatus{j} = status{j};
        prevOn(j) = onStation(j);
        if strcmp(status{j}, 'complete') || strcmp(status{j}, 'failed')
            started(j) = true;
        end
    end
end

% Impossible tasks still open at the horizon
for j = 1:nT
    if isImp(j) && ~impossibleNoted(j)
        events(end+1) = makeEvent(cfg.sim.tEnd, 'impossible', j, 0, 0, 0, '', ...
            'data-only', sprintf('t=%gs: task %d is impossible', cfg.sim.tEnd, j), false); %#ok<AGROW>
    end
end

if ~isempty(events)
    [~, ord] = sort([events.t]);
    events = events(ord);
end
end

function txt = reassignText(ev, strategy)
algo = 'BDTR';
if contains(lower(char(string(strategy))), 'star')
    algo = 'STAR';
elseif strcmpi(char(string(strategy)), 'novel')
    algo = 'NOVEL';
elseif strcmpi(char(string(strategy)), 'greedy-fleet')
    algo = 'GREEDY-FLEET';
end
if ev.newUAV > 0 && ev.oldUAV > 0
    txt = sprintf('t=%gs: %s moved task %d from drone %d to drone %d (%s)', ...
        ev.time, algo, ev.taskIdx, ev.oldUAV, ev.newUAV, ev.reason);
elseif ev.newUAV > 0
    txt = sprintf('t=%gs: %s assigned task %d to drone %d (%s)', ...
        ev.time, algo, ev.taskIdx, ev.newUAV, ev.reason);
else
    txt = sprintf('t=%gs: %s unassigned task %d from drone %d (%s)', ...
        ev.time, algo, ev.taskIdx, ev.oldUAV, ev.reason);
end
end

function ev = makeEvent(t, type, task, uav, from, to, payload, reason, text, realloc)
ev = struct('t', t, 'type', type, 'task', task, 'uav', uav, 'from', from, 'to', to, ...
    'payload', payload, 'reason', reason, 'text', text, 'realloc', logical(realloc));
end

function c = demoCountsFromEvents(events)
% Split the existing reallocation events into demo display categories.
c = struct('reassignments', 0, 'midMission', 0, 'recoveryAssign', 0, ...
    'unassigned', 0, 'reallocEvents', 0);
for e = 1:numel(events)
    ev = events(e);
    if ~ev.realloc
        continue;
    end
    c.reallocEvents = c.reallocEvents + 1;
    if strcmp(ev.reason, 'BDTR-MidwayRelease')
        c.midMission = c.midMission + 1;
    elseif strcmp(ev.type, 'reassigned') && ev.from > 0 && ev.to > 0 && ev.from ~= ev.to
        c.reassignments = c.reassignments + 1;
    elseif ev.from == 0 && ev.to > 0
        c.recoveryAssign = c.recoveryAssign + 1;
    elseif ev.from > 0 && ev.to == 0
        c.unassigned = c.unassigned + 1;
    end
end
end

function m = metricsForJson(metrics)
m = struct();
fns = fieldnames(metrics);
for i = 1:numel(fns)
    val = metrics.(fns{i});
    if isnumeric(val) && isscalar(val) && isnan(val)
        m.(fns{i}) = [];
    else
        m.(fns{i}) = val;
    end
end
end

function summary = finalTaskSummary(tasks, isImp)
nT = numel(tasks);
summary = repmat(struct('status', '', 'assignedUAV', 0, 'completeTime', [], ...
    'failTime', [], 'impossible', false), 1, nT);
for j = 1:nT
    summary(j).status = tasks(j).status;
    summary(j).assignedUAV = tasks(j).assignedUAV;
    if ~isnan(tasks(j).completeTime)
        summary(j).completeTime = tasks(j).completeTime;
    end
    if isfield(tasks, 'failTime') && ~isnan(tasks(j).failTime)
        summary(j).failTime = tasks(j).failTime;
    end
    summary(j).impossible = isImp(j);
end
end

function s = scenarioSummary(cfg)
s = struct();
s.tEnd = cfg.sim.tEnd;
s.dt = cfg.sim.dt;
s.nUAV = numel(cfg.uav);
s.nTask = numel(cfg.task);
s.capabilities = cfg.capabilities;
s.worldBox = [100, 100, 25];
if isfield(cfg, 'cost') && isfield(cfg.cost, 'refDistance')
    % keep default unless caller stored world
end
uavs = repmat(struct('name', '', 'position', [0 0 0], 'capabilities', {{}}, 'speed', 5), 1, numel(cfg.uav));
for i = 1:numel(cfg.uav)
    uavs(i).name = cfg.uav(i).name;
    uavs(i).position = cfg.uav(i).position;
    uavs(i).capabilities = cfg.uav(i).capabilities;
    uavs(i).speed = cfg.uav(i).speed;
end
s.uavs = uavs;
tasks = repmat(struct('name', '', 'location', [0 0 0], 'requiredCap', '', ...
    'execTime', 0, 'priority', 1, 'deadline', 0, 'releaseTime', 0), 1, numel(cfg.task));
for j = 1:numel(cfg.task)
    tasks(j).name = cfg.task(j).name;
    tasks(j).location = cfg.task(j).location;
    req = cfg.task(j).requiredCap;
    if iscell(req)
        tasks(j).requiredCap = req{1};
    else
        tasks(j).requiredCap = char(string(req));
    end
    tasks(j).execTime = cfg.task(j).execTime;
    tasks(j).priority = cfg.task(j).priority;
    tasks(j).deadline = cfg.task(j).deadline;
    tasks(j).releaseTime = cfg.task(j).releaseTime;
end
s.tasks = tasks;
if isfield(cfg, 'capabilityChanges')
    s.capabilityChanges = cfg.capabilityChanges;
else
    s.capabilityChanges = struct('uavIndex', {}, 'capability', {}, 'changeTime', {});
end
if isfield(cfg, 'initMode')
    s.initMode = cfg.initMode;
else
    s.initMode = 'priority';
end
end

function restoreDemoWarnings(w1, w2, w3)
warning(w1);
warning(w2);
warning(w3);
end
