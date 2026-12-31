function demo_validate_counters()
% DEMO_VALIDATE_COUNTERS  Check that replay-log counters match MATLAB metrics
%   on a 5-drone / 18-task demo-style scenario.

thisDir = fileparts(mfilename('fullpath'));
addpath(thisDir);

scenario = demoPresetScenario(7);
cfg = demo_build_cfg(scenario);
logOut = demo_run(cfg, 'both');

nFail = 0;
for key = {'bdtr', 'star'}
    runLog = logOut.runs.(key{1});
    last = runLog.frames(end);
    nCompleted = sum(strcmp(last.ts, 'complete'));
    nMissed = 0;
    nImp = 0;
    for j = 1:numel(last.ts)
        if strcmp(last.tv{j}, 'missed')
            nMissed = nMissed + 1;
        end
    end
    nImp = sum(runLog.impossible);
    nUnfin = 0;
    for j = 1:numel(last.ts)
        if ~strcmp(last.ts{j}, 'complete') && ~strcmp(last.tv{j}, 'missed') && ~runLog.impossible(j)
            nUnfin = nUnfin + 1;
        end
    end
    nRealloc = 0;
    nReassign = 0;
    nMid = 0;
    nRecovery = 0;
    nUnassigned = 0;
    for e = 1:numel(runLog.events)
        ev = runLog.events(e);
        if ~ev.realloc
            continue;
        end
        nRealloc = nRealloc + 1;
        if strcmp(ev.reason, 'BDTR-MidwayRelease')
            nMid = nMid + 1;
        elseif strcmp(ev.type, 'reassigned') && ev.from > 0 && ev.to > 0 && ev.from ~= ev.to
            nReassign = nReassign + 1;
        elseif ev.from == 0 && ev.to > 0
            nRecovery = nRecovery + 1;
        elseif ev.from > 0 && ev.to == 0
            nUnassigned = nUnassigned + 1;
        end
    end
    nSplit = nReassign + nMid + nRecovery + nUnassigned;

    m = runLog.metrics;
    checks = { ...
        'nCompleted', nCompleted, m.nCompleted; ...
        'nDeadlineMiss', nMissed, m.nDeadlineMiss; ...
        'nImpossible', nImp, m.nImpossible; ...
        'nUnfinished', nUnfin, m.nUnfinished; ...
        'reallocationCount', nRealloc, m.reallocationCount; ...
        'splitSum', nSplit, m.reallocationCount; ...
        'demoCounts.reassignments', runLog.demoCounts.reassignments, nReassign; ...
        'demoCounts.midMission', runLog.demoCounts.midMission, nMid; ...
        'demoCounts.recoveryAssign', runLog.demoCounts.recoveryAssign, nRecovery; ...
        'demoCounts.unassigned', runLog.demoCounts.unassigned, nUnassigned};

    fprintf(['%s  completed=%d missed=%d impossible=%d unfinished=%d realloc=%d ' ...
        'reassign=%d midway=%d recovery=%d unassigned=%d  completion=%.1f%%\n'], ...
        runLog.algorithm, m.nCompleted, m.nDeadlineMiss, m.nImpossible, ...
        m.nUnfinished, m.reallocationCount, nReassign, nMid, nRecovery, nUnassigned, ...
        100 * m.completionRate);

    for c = 1:size(checks, 1)
        if checks{c, 2} ~= checks{c, 3}
            nFail = nFail + 1;
            fprintf('[FAIL] %s %s: log %g vs metric %g\n', runLog.algorithm, checks{c, 1}, checks{c, 2}, checks{c, 3});
        else
            fprintf('[PASS] %s %s = %g\n', runLog.algorithm, checks{c, 1}, checks{c, 3});
        end
    end
end

if nFail > 0
    error('demo_validate_counters:mismatch', 'Replay counters do not match MATLAB metrics.');
end
fprintf('Demo-preset counters match MATLAB metrics.\n');
end

function scenario = demoPresetScenario(seed)
rng(seed, 'twister');
nT = 25;
scenario = struct();
scenario.tEnd = 250;
scenario.dt = 1;
scenario.capabilities = {'Camera', 'Thermal'};
scenario.uavs = [ ...
    struct('name', 'UAV1', 'position', [12 12 10], 'capabilities', {{'Camera', 'Thermal'}}, 'speed', 5), ...
    struct('name', 'UAV2', 'position', [12 18 10], 'capabilities', {{'Camera'}}, 'speed', 5), ...
    struct('name', 'UAV3', 'position', [18 12 10], 'capabilities', {{'Thermal'}}, 'speed', 5), ...
    struct('name', 'UAV4', 'position', [18 18 10], 'capabilities', {{'Camera', 'Thermal'}}, 'speed', 5), ...
    struct('name', 'UAV5', 'position', [15 15 12], 'capabilities', {{'Camera', 'Thermal'}}, 'speed', 5)];

nAtZero = round(0.4 * nT);
order = randperm(nT);
late = false(1, nT);
late(order(nAtZero + 1:end)) = true;
tasks = repmat(struct('name', '', 'location', [0 0 0], 'requiredCap', 'Camera', ...
    'execTime', 20, 'priority', 1, 'releaseTime', 0, 'deadline', 200), 1, nT);
for j = 1:nT
    x = 10 + 80 * rand();
    y = 10 + 80 * rand();
    z = 4 + 16 * rand();
    if mod(j, 2) == 1
        req = 'Camera';
    else
        req = 'Thermal';
    end
    rel = 0;
    if late(j)
        rel = round(140 * rand());
    end
    dist = norm([x y z] - [15 15 10]);
    relDl = round(max(70, dist / 5 + 55 + 25 * rand()));
    tasks(j).name = sprintf('Task%d', j);
    tasks(j).location = round([x y z], 1);
    tasks(j).requiredCap = req;
    tasks(j).execTime = 16 + round(8 * rand());
    tasks(j).priority = mod(j, 3) + 1;
    tasks(j).releaseTime = rel;
    tasks(j).deadline = min(250, rel + relDl);
end
scenario.tasks = tasks;
scenario.capabilityChanges = [ ...
    struct('uavIndex', 2, 'capability', 'Camera', 'changeTime', 48), ...
    struct('uavIndex', 3, 'capability', 'Thermal', 'changeTime', 88)];
scenario.seed = seed;
end
