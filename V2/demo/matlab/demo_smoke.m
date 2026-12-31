function demo_smoke()
% DEMO_SMOKE  Tiny end-to-end check of cfg build, traced run, and JSON log.
thisDir = fileparts(mfilename('fullpath'));
addpath(thisDir);

scenario = struct();
scenario.tEnd = 80;
scenario.dt = 1;
scenario.capabilities = {'Camera', 'Thermal'};
scenario.uavs = [ ...
    struct('name', 'UAV1', 'position', [12 12 10], 'capabilities', {{'Camera', 'Thermal'}}, 'speed', 5), ...
    struct('name', 'UAV2', 'position', [18 18 10], 'capabilities', {{'Camera'}}, 'speed', 5), ...
    struct('name', 'UAV3', 'position', [18 12 10], 'capabilities', {{'Thermal'}}, 'speed', 5)];
scenario.tasks = [ ...
    struct('name', 'Task1', 'location', [30 30 8], 'requiredCap', 'Camera', 'execTime', 8, 'priority', 3, 'releaseTime', 0, 'deadline', 70), ...
    struct('name', 'Task2', 'location', [40 20 8], 'requiredCap', 'Thermal', 'execTime', 8, 'priority', 2, 'releaseTime', 0, 'deadline', 70), ...
    struct('name', 'Task3', 'location', [25 45 8], 'requiredCap', 'Camera', 'execTime', 8, 'priority', 1, 'releaseTime', 10, 'deadline', 75)];
scenario.capabilityChanges = struct('uavIndex', 1, 'capability', 'Camera', 'changeTime', 20);

cfg = demo_build_cfg(scenario);
assert(numel(cfg.uav) == 3);
assert(numel(cfg.task) == 3);
assert(cfg.logTrace == true);

logOut = demo_run(cfg, 'both');
assert(isfield(logOut.runs, 'bdtr') && isfield(logOut.runs, 'star'));
assert(logOut.runs.bdtr.metrics.nCompleted + logOut.runs.bdtr.metrics.nDeadlineMiss ...
    + logOut.runs.bdtr.metrics.nImpossible + logOut.runs.bdtr.metrics.nUnfinished == 3);
assert(numel(logOut.runs.bdtr.frames) == 81);
assert(numel(logOut.runs.star.frames) == 81);

outPath = fullfile(thisDir, '..', 'runs', 'smoke_log.json');
if ~exist(fileparts(outPath), 'dir')
    mkdir(fileparts(outPath));
end
fid = fopen(outPath, 'w');
fwrite(fid, jsonencode(logOut), 'char');
fclose(fid);
fprintf('SMOKE OK  BDTR completed=%d missed=%d impossible=%d realloc=%d\n', ...
    logOut.runs.bdtr.metrics.nCompleted, logOut.runs.bdtr.metrics.nDeadlineMiss, ...
    logOut.runs.bdtr.metrics.nImpossible, logOut.runs.bdtr.metrics.reallocationCount);
fprintf('SMOKE OK  STAR completed=%d missed=%d impossible=%d realloc=%d\n', ...
    logOut.runs.star.metrics.nCompleted, logOut.runs.star.metrics.nDeadlineMiss, ...
    logOut.runs.star.metrics.nImpossible, logOut.runs.star.metrics.reallocationCount);
end
