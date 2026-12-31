function cfg = demo_build_cfg(scenario)
% DEMO_BUILD_CFG  Turn a browser scenario struct/JSON into a sim cfg.
%   Uses the same field names and defaults as V2/shared/generators/common_config.m.

if ischar(scenario) || isstring(scenario)
    txt = fileread(char(scenario));
    scenario = jsondecode(txt);
end
if ~isstruct(scenario)
    error('demo_build_cfg:badScenario', 'Scenario must be a struct or JSON file path.');
end

cfg = struct();
cfg.scenario = 'demo';
cfg.strategies = {'bdtr'};

if isfield(scenario, 'capabilities') && ~isempty(scenario.capabilities)
    cfg.capabilities = asCellstr(scenario.capabilities);
else
    cfg.capabilities = {'Camera', 'Thermal'};
end

if ~isfield(scenario, 'uavs') || isempty(scenario.uavs)
    error('demo_build_cfg:noUAV', 'Scenario needs at least one UAV.');
end
if ~isfield(scenario, 'tasks') || isempty(scenario.tasks)
    error('demo_build_cfg:noTask', 'Scenario needs at least one task.');
end

uavIn = scenario.uavs;
if iscell(uavIn)
    nU = numel(uavIn);
else
    nU = numel(uavIn);
end
cfg.uav = repmat(struct('name', '', 'position', [0 0 0], 'capabilities', {{}}, 'speed', 5), 1, nU);
for i = 1:nU
    u = elem(uavIn, i);
    if isfield(u, 'name') && ~isempty(u.name)
        cfg.uav(i).name = char(string(u.name));
    else
        cfg.uav(i).name = sprintf('UAV%d', i);
    end
    cfg.uav(i).position = asXYZ(u.position, [15 15 10]);
    if isfield(u, 'capabilities') && ~isempty(u.capabilities)
        cfg.uav(i).capabilities = asCellstr(u.capabilities);
    else
        cfg.uav(i).capabilities = cfg.capabilities(1);
    end
    if isfield(u, 'speed') && ~isempty(u.speed)
        cfg.uav(i).speed = double(u.speed);
    else
        cfg.uav(i).speed = 5;
    end
end

taskIn = scenario.tasks;
nT = numel(taskIn);
cfg.task = repmat(struct('name', '', 'location', [0 0 0], 'requiredCap', {{}}, ...
    'execTime', 20, 'priority', 1, 'deadline', 100, 'releaseTime', 0), 1, nT);
for j = 1:nT
    tk = elem(taskIn, j);
    if isfield(tk, 'name') && ~isempty(tk.name)
        cfg.task(j).name = char(string(tk.name));
    else
        cfg.task(j).name = sprintf('Task%d', j);
    end
    cfg.task(j).location = asXYZ(tk.location, [50 50 10]);
    if isfield(tk, 'requiredCap') && ~isempty(tk.requiredCap)
        req = asCellstr(tk.requiredCap);
        cfg.task(j).requiredCap = req(1);
    elseif isfield(tk, 'requiredPayload') && ~isempty(tk.requiredPayload)
        req = asCellstr(tk.requiredPayload);
        cfg.task(j).requiredCap = req(1);
    else
        cfg.task(j).requiredCap = cfg.capabilities(1);
    end
    if isfield(tk, 'execTime') && ~isempty(tk.execTime)
        cfg.task(j).execTime = double(tk.execTime);
    else
        cfg.task(j).execTime = 20;
    end
    if isfield(tk, 'priority') && ~isempty(tk.priority)
        cfg.task(j).priority = double(tk.priority);
    else
        cfg.task(j).priority = 1;
    end
    if isfield(tk, 'releaseTime') && ~isempty(tk.releaseTime)
        cfg.task(j).releaseTime = double(tk.releaseTime);
    else
        cfg.task(j).releaseTime = 0;
    end
    if isfield(tk, 'deadline') && ~isempty(tk.deadline)
        cfg.task(j).deadline = double(tk.deadline);
    else
        cfg.task(j).deadline = min(250, cfg.task(j).releaseTime + 180);
    end
    if cfg.task(j).releaseTime > 250
        error('demo_build_cfg:releaseTooLate', 'Task %d releaseTime must be 250 s or less.', j);
    end
    if cfg.task(j).deadline > 250
        error('demo_build_cfg:deadlineTooLate', 'Task %d deadline must be 250 s or less.', j);
    end
    if isfield(tk, 'relativeDeadline') && ~isempty(tk.relativeDeadline)
        cfg.task(j).relativeDeadline = double(tk.relativeDeadline);
    else
        cfg.task(j).relativeDeadline = cfg.task(j).deadline - cfg.task(j).releaseTime;
    end
end

cfg.capabilityChanges = struct('uavIndex', {}, 'capability', {}, 'changeTime', {});
failIn = [];
if isfield(scenario, 'capabilityChanges') && ~isempty(scenario.capabilityChanges)
    failIn = scenario.capabilityChanges;
elseif isfield(scenario, 'payloadFailures') && ~isempty(scenario.payloadFailures)
    failIn = scenario.payloadFailures;
end
if ~isempty(failIn)
    nF = numel(failIn);
    for k = 1:nF
        f = elem(failIn, k);
        cap = f.capability;
        if iscell(cap)
            cap = cap{1};
        end
        changeTime = double(f.changeTime);
        if changeTime > 250
            error('demo_build_cfg:failureTooLate', 'Payload failure time must be 250 s or less.');
        end
        cfg.capabilityChanges(k) = struct( ...
            'uavIndex', double(f.uavIndex), ...
            'capability', char(string(cap)), ...
            'changeTime', changeTime);
    end
end

worldBox = [100, 100, 25];
if isfield(scenario, 'world') && isstruct(scenario.world) && isfield(scenario.world, 'size')
    worldBox = double(scenario.world.size(:)');
    if numel(worldBox) < 3
        worldBox = [worldBox, 25];
    end
elseif isfield(scenario, 'worldBox')
    worldBox = double(scenario.worldBox(:)');
end
worldDiag = norm(worldBox);

tEnd = 250;
dt = 1;
if isfield(scenario, 'tEnd') && ~isempty(scenario.tEnd)
    tEnd = double(scenario.tEnd);
end
if tEnd > 250
    error('demo_build_cfg:tEndTooLong', 'Demo horizon tEnd must be 250 s or less, got %g.', tEnd);
end
if isfield(scenario, 'dt') && ~isempty(scenario.dt)
    dt = double(scenario.dt);
end

cfg.sim.tEnd = tEnd;
cfg.sim.dt = dt;
cfg.sim.includeTravel = true;
cfg.sim.playback = 0.05;
cfg.sim.visualize = false;

cfg.bdtr.gamma = 0.5;
cfg.bdtr.delta = 0.9;
cfg.bdtr.alpha = 0.5;
cfg.bdtr.nominalCapacity = ceil(nT / nU);

cfg.cost.refDistance = worldDiag;
cfg.cost.refSpeed = 5;
cfg.cost.refExecTime = 24;
cfg.cost.refQueueLen = cfg.bdtr.nominalCapacity;
cfg.cost.wDistance = 0.5;
cfg.cost.wWorkload = 0.3;
cfg.cost.wCompletion = 0.2;
cfg.cost.disruptionPenalty = 0.4;
cfg.cost.dummyCost = 1e6;

if isfield(scenario, 'initMode') && ~isempty(scenario.initMode)
    cfg.initMode = char(string(scenario.initMode));
end
if isfield(scenario, 'seed') && ~isempty(scenario.seed)
    cfg.demoSeed = double(scenario.seed);
end
cfg.logTrace = true;
end

function item = elem(arr, i)
if iscell(arr)
    item = arr{i};
else
    item = arr(i);
end
end

function xyz = asXYZ(v, fallback)
if nargin < 2
    fallback = [0 0 0];
end
if isempty(v)
    xyz = fallback;
    return;
end
xyz = double(v(:)');
if numel(xyz) < 3
    xyz = [xyz, zeros(1, 3 - numel(xyz))];
end
xyz = xyz(1:3);
end

function c = asCellstr(v)
if iscell(v)
    c = cellfun(@(x) char(string(x)), v, 'UniformOutput', false);
elseif isstring(v)
    c = cellstr(v);
elseif ischar(v)
    c = {v};
else
    c = cellstr(string(v));
end
c = c(:)';
end
