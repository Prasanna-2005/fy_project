function T = run_study_cases(items, algo, window, withOwnMetrics)
% RUN_STUDY_CASES  Run saved cases for one method and return one row per run.
%   items:  struct array in the format of V2/shared/datasets/*.mat ('runs')
%   algo:   'BDTR', 'STAR', 'NONE' (do-nothing reference), 'GREEDY', 'GREEDY-FLEET',
%           or 'STAR-PERIODIC' (STAR's planner in greedy_sim, for cfg.replanEverySec)
%   window: attack window in seconds, copied into the output
%   withOwnMetrics: optional, default false. Adds this project's own scores under
%           clear names (used only by V2/studies/own_metrics/).
%   Columns: the main result columns, with R_task, R_time and CRI as the BDTR
%   paper's Eqs. 5-7, plus the values behind them. Writes no files.
%   Use one MATLAB process per method: both methods have a function named sim.

if nargin < 4, withOwnMetrics = false; end
studiesDir = fileparts(fileparts(mfilename('fullpath')));
v2Dir   = fileparts(studiesDir);
bdtrDir = fullfile(v2Dir, 'BDTR', 'matlab');
starDir = fullfile(v2Dir, 'STAR', 'matlab');
warnState = warning('off', 'MATLAB:dispatcher:nameConflict');
restoreWarn = onCleanup(@() warning(warnState)); %#ok<NASGU>
addpath(fullfile(v2Dir, 'shared', 'metrics'), fullfile(v2Dir, 'demo', 'matlab'), ...
    fullfile(v2Dir, 'GREEDY', 'matlab'), '-end');
if startsWith(algo, 'STAR')
    useDir = starDir; otherDir = bdtrDir;
else
    useDir = bdtrDir; otherDir = starDir;
end
if any(strcmpi(strsplit(path, pathsep), otherDir)), rmpath(otherDir); end
addpath(useDir);
clear sim;

n = numel(items);
rows = cell(n, 1);
t0 = tic;
for r = 1:n
    item = items(r);
    cfg = item.cfg;
    cfg.logTrace = true;   % snapshots only; decisions are unchanged
    switch algo
        case 'BDTR', res = sim(cfg, 'bdtr');         m = res.metrics;
        case 'STAR', res = sim(cfg, 'star-realloc'); m = res.metrics;
        case 'GREEDY', res = greedy_sim(cfg, 'greedy');              m = res.metrics;
        case 'GREEDY-FLEET', res = greedy_sim(cfg, 'greedy-fleet');  m = res.metrics;
        case 'STAR-PERIODIC', res = greedy_sim(cfg, 'star');         m = res.metrics;
        case 'NONE', res = do_nothing_sim(cfg);      m = basicMetrics(res, cfg);
        otherwise,   error('run_study_cases:badAlgo', 'Unknown algo "%s".', algo);
    end
    st = {res.tasks.status};
    unfinished = mean(~strcmp(st, 'complete') & ~strcmp(st, 'failed'));
    assert(abs(m.completionRate + m.failedRate + unfinished - 1) < 1e-9, 'Outcome conservation failed.');

    row = struct('algorithm', string(algo), 'scenario', string(item.scenario), ...
        'experiment', string(item.experiment), 'strategy_label', string(item.strategyLabel), ...
        'strategy_code', string(item.strategyCode), 'strength', item.strength, ...
        'realised_slots', item.realisedSlots, 'run_index', item.runIndex, 'seed', item.seed, ...
        'instance_seed', item.instanceSeed, 'attack_seed', item.attackSeed, ...
        'timing_window_min_s', window(1), 'timing_window_max_s', window(2));
    shared = {'feasibilityRate', 'completionRate', 'failedRate', 'reallocationCount', ...
        'preemptionCount', 'meanCompletionTime', 'overloadExecSteps', 'overloadUavSteps', ...
        'overloadActivations', 'nCompleted', 'nImpossible', 'nDeadlineMiss', 'nUnfinished', ...
        'completionRateFeasible'};
    for f = 1:numel(shared)
        if isfield(m, shared{f}), row.(shared{f}) = m.(shared{f}); else, row.(shared{f}) = NaN; end
    end
    row.unfinishedRate = unfinished;
    if isfield(m, 'solver_ms_median')
        row.solver_ms_median = m.solver_ms_median;
        row.solver_ms_p95 = m.solver_ms_p95;
        row.screened_count = m.screened_count;
        row.displaced_count = m.displaced_count;
    end
    pe = paper_exact_metrics(res, cfg);
    for f = fieldnames(pe)'
        row.(f{1}) = pe.(f{1});
    end
    if withOwnMetrics
        row.priorityCompletionScore = m.R_task;
        row.completionTimeScore = m.R_time;
        row.completionTimelinessScore = m.CRI;
        row.salvageFraction = m.throughputRecovery;
        row.meanPostCompTime = m.meanPostCompTime;
        row.queueRecoveryScore = m.R_time_legacy;
        row.queueCompositeScore = m.CRI_legacy;
    end
    rows{r} = struct2table(row);
    if mod(r, 60) == 0 || r == n
        fprintf('  [%s | %s] %d/%d (%.0f s)\n', algo, item.scenario, r, n, toc(t0));
    end
end
T = vertcat(rows{:});
end

function m = basicMetrics(res, cfg)
nT = numel(res.tasks);
m.completionRate = sum(strcmp({res.tasks.status}, 'complete')) / nT;
m.failedRate = sum(strcmp({res.tasks.status}, 'failed')) / nT;
fc = classify_failures(res.tasks, cfg);
m.nCompleted = fc.nCompleted;
m.nImpossible = fc.nImpossible;
m.nDeadlineMiss = fc.nDeadlineMiss;
m.nUnfinished = fc.nUnfinished;
m.completionRateFeasible = fc.completionRateFeasible;
end
