function measure_bdtr_mc_timing()
% MEASURE_BDTR_MC_TIMING  Measure BDTR allocation/reallocation solver latency
%   on the 600 Monte Carlo runs (mc_small.mat, mc_large.mat) using the exact
%   same per-call tic/toc scope as STAR's star_plan calls.
%
%   Writes V2/BDTR/results/montecarlo/bdtr_mc_timing.csv.
%   Leaves V2/shared/ and bdtr_mc_runs.csv completely untouched.

starDir = fileparts(mfilename('fullpath'));
rootDir = fileparts(fileparts(starDir));
bdtrDir = fullfile(rootDir, 'BDTR', 'matlab');
addpath(fullfile(rootDir, 'shared', 'config'));
addpath(bdtrDir);  % for move_fleet_step, stretched_exec, overload_params

cfgExp = experiment_config();
dsDir  = cfgExp.paths.datasetsDir;
outDir = fullfile(rootDir, 'BDTR', 'results', 'montecarlo');

% Verify against bdtr_mc_runs.csv
Tmc = readtable(fullfile(outDir, 'bdtr_mc_runs.csv'), 'TextType', 'string');

nSc   = numel(cfgExp.scenarios.names);
nRuns = cfgExp.montecarlo.nRuns;
total = nSc * nRuns;

rows = cell(total, 6);
rowIdx = 0;

% Warmup JIT once on first run
loadedWarm = load(fullfile(dsDir, 'mc_small.mat'), 'runs');
runBdtrTimed(loadedWarm.runs(1).cfg);

fprintf('Measuring BDTR MC execution speed across %d runs...\n', total);
for scIdx = 1:nSc
    scName = cfgExp.scenarios.names{scIdx};
    loaded = load(fullfile(dsDir, sprintf('mc_%s.mat', scName)), 'runs');
    runs   = loaded.runs;
    for rIdx = 1:nRuns
        item = runs(rIdx);
        [compRate, timesMs] = runBdtrTimed(item.cfg);
        rowIdx = rowIdx + 1;
        assert(abs(compRate - Tmc.completionRate(rowIdx)) < 1e-12, ...
            'Mismatch with bdtr_mc_runs.csv at row %d', rowIdx);
        medMs = median(timesMs);
        p95Ms = calcPrctile95(timesMs);
        totMs = sum(timesMs);
        rows(rowIdx, :) = {string(scName), item.seed, medMs, p95Ms, totMs, numel(timesMs)};
    end
end

T = cell2table(rows, 'VariableNames', {'scenario', 'seed', 'solver_ms_median', 'solver_ms_p95', 'solver_ms_total', 'n_calls'});
outCsv = fullfile(outDir, 'bdtr_mc_timing.csv');
writetable(T, outCsv);
fprintf('Saved BDTR MC timing to %s\n', outCsv);
for scCell = {'small', 'large'}
    m = strcmpi(T.scenario, scCell{1});
    fprintf('  BDTR %-5s MC: median(solver_ms_median)=%.4f ms, median(solver_ms_p95)=%.4f ms\n', ...
        scCell{1}, median(T.solver_ms_median(m)), median(T.solver_ms_p95(m)));
end
end

function [compRate, solverTimes] = runBdtrTimed(cfg)
uavs  = makeFleet(cfg);
tasks = makeTaskSet(cfg);
solverTimes = [];

initTasks = find([tasks.releaseTime] <= 0);
pendingTasks = find([tasks.releaseTime] > 0);
for pIdx = pendingTasks
    tasks(pIdx).status = 'pending';
end

if ~isempty(initTasks)
    t0s = tic;
    [uavs, tasks] = bdtrInitialAllocation(uavs, tasks, initTasks);
    solverTimes(end+1) = toc(t0s) * 1000; %#ok<AGROW>
end

for t = 0:cfg.sim.dt:cfg.sim.tEnd
    for j = 1:numel(tasks)
        if strcmp(tasks(j).status, 'pending') && t >= tasks(j).releaseTime
            trs = tic;
            [uavs, tasks] = bdtrAssignSingleTask(uavs, tasks, j);
            solverTimes(end+1) = toc(trs) * 1000; %#ok<AGROW>
        end
    end

    [uavs, justChanged, degradedUAVs] = fireCapabilityChanges(uavs, cfg, t);
    if justChanged
        for dIdx = 1:numel(degradedUAVs)
            u_fail = degradedUAVs(dIdx);
            tRe = tic;
            [uavs, tasks] = bdtrReallocation(uavs, tasks, u_fail, t);
            solverTimes(end+1) = toc(tRe) * 1000; %#ok<AGROW>
        end
    end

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

    [uavs, tasks] = move_fleet_step(uavs, tasks, t, cfg.sim.dt, cfg);
end

compRate = sum(strcmp({tasks.status}, 'complete')) / numel(tasks);
end

function [uavs, tasks] = bdtrInitialAllocation(uavs, tasks, taskIndices)
subPriorities = [tasks(taskIndices).priority];
[~, ord] = sortrows([-subPriorities(:), taskIndices(:)]);
orderedTasks = taskIndices(ord);
for idx = 1:numel(orderedTasks)
    k = orderedTasks(idx);
    req = tasks(k).requiredCap;
    cand = [];
    for u = 1:numel(uavs)
        if all(ismember(req, uavs(u).capabilities))
            cand(end+1) = u; %#ok<AGROW>
        end
    end
    if isempty(cand)
        tasks(k).status = 'atrisk';
    else
        loads = arrayfun(@(u) numel(u.queue), uavs(cand));
        minLoad = min(loads);
        u_target = min(cand(loads == minLoad));
        uavs(u_target).queue(end+1) = k;
        tasks(k).assignedUAV = u_target;
        tasks(k).status = 'assigned';
    end
end
for i = 1:numel(uavs)
    if ~isempty(uavs(i).queue)
        uavs(i).assignedTask = uavs(i).queue(1);
    end
end
end

function [uavs, tasks] = bdtrAssignSingleTask(uavs, tasks, k)
req = tasks(k).requiredCap;
cand = [];
for u = 1:numel(uavs)
    if all(ismember(req, uavs(u).capabilities))
        cand(end+1) = u; %#ok<AGROW>
    end
end
if isempty(cand)
    tasks(k).status = 'atrisk';
else
    loads = arrayfun(@(u) numel(u.queue), uavs(cand));
    u_target = min(cand(loads == min(loads)));
    uavs(u_target).queue(end+1) = k;
    tasks(k).assignedUAV = u_target;
    tasks(k).status = 'assigned';
    if uavs(u_target).assignedTask == 0
        uavs(u_target).assignedTask = k;
    end
end
end

function [uavs, tasks] = bdtrReallocation(uavs, tasks, u_fail, t)
q_fail = uavs(u_fail).queue;
k_invalid = [];
for idx = 1:numel(q_fail)
    k = q_fail(idx);
    if ~all(ismember(tasks(k).requiredCap, uavs(u_fail).capabilities))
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
            if all(ismember(req, uavs(u).capabilities))
                u_cand(end+1) = u; %#ok<AGROW>
            end
        end
        if ~isempty(u_cand)
            loads = arrayfun(@(u) numel(u.queue), uavs(u_cand));
            u_target = min(u_cand(loads == min(loads)));
            uavs(u_target).queue(end+1) = k;
            tasks(k).assignedUAV = u_target;
            tasks(k).status = 'assigned';
            if uavs(u_target).assignedTask == 0
                uavs(u_target).assignedTask = k;
            end
        else
            tasks(k).assignedUAV = 0;
            tasks(k).status = 'atrisk';
        end
    end
end

u_donor = setdiff(1:numel(uavs), u_fail);
while true
    if isempty(u_donor); break; end
    donor_loads = arrayfun(@(u) numel(u.queue), uavs(u_donor));
    u_d = min(u_donor(donor_loads == max(donor_loads)));
    if numel(uavs(u_d).queue) - numel(uavs(u_fail).queue) <= 1
        break;
    end
    candTasks = uavs(u_d).queue;
    swappable = [];
    for qIdx = candTasks
        if all(ismember(tasks(qIdx).requiredCap, uavs(u_fail).capabilities))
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
        tasks(k_star).arrivalTime = NaN;
    else
        u_donor = setdiff(u_donor, u_d);
    end
end
end

function uavs = makeFleet(cfg)
n = numel(cfg.uav);
uavs = repmat(struct('name','', 'position',[0 0 0], 'capabilities',{{}}, 'speed',0, 'assignedTask',0, 'queue',[]), 1, n);
for i = 1:n
    uavs(i).name = cfg.uav(i).name;
    uavs(i).position = cfg.uav(i).position;
    uavs(i).capabilities = cfg.uav(i).capabilities;
    uavs(i).speed = cfg.uav(i).speed;
end
end

function tasks = makeTaskSet(cfg)
n = numel(cfg.task);
tasks = repmat(struct('name','', 'location',[0 0 0], 'requiredCap',{{}}, 'execTime',0, 'priority',1, ...
    'deadline',Inf, 'assignedUAV',0, 'status','unassigned', 'atriskReason','', ...
    'completeTime',NaN, 'arrivalTime',NaN, 'releaseTime',0), 1, n);
for j = 1:n
    tasks(j).name = cfg.task(j).name;
    tasks(j).location = cfg.task(j).location;
    tasks(j).requiredCap = cfg.task(j).requiredCap;
    tasks(j).execTime = cfg.task(j).execTime;
    tasks(j).priority = cfg.task(j).priority;
    tasks(j).deadline = cfg.task(j).deadline;
    if isfield(cfg.task(j), 'releaseTime') && ~isempty(cfg.task(j).releaseTime)
        tasks(j).releaseTime = cfg.task(j).releaseTime;
    end
end
end

function [uavs, changed, degradedUAVs] = fireCapabilityChanges(uavs, cfg, t)
changed = false;
degradedUAVs = [];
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
        end
    end
end
end

function val = calcPrctile95(x)
xs = sort(x(:));
n = numel(xs);
if n == 0; val = 0; elseif n == 1; val = xs(1);
else
    pos = 0.95 * n + 0.5;
    if pos <= 1; val = xs(1);
    elseif pos >= n; val = xs(n);
    else
        lo = floor(pos); hi = ceil(pos);
        val = xs(lo) + (pos - lo) * (xs(hi) - xs(lo));
    end
end
end
