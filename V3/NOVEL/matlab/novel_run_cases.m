function T = novel_run_cases(items, algo, window, opts)
% NOVEL_RUN_CASES  Run saved cases for NOVEL (or a reference) and return one row per run.
%   Copy of studies/common/run_study_cases.m with the same columns and checks,
%   plus the methods 'NOVEL' and 'GREEDY-FLEET' run through novel_sim.
%   items:  struct array in the format of shared/datasets/*.mat ('runs')
%   algo:   'NOVEL', 'GREEDY-FLEET', 'GREEDY', 'BDTR' or 'STAR'
%   window: attack window in seconds, copied into the output
%   opts:   novel_params overrides for 'NOVEL' (ablations)
%   Each run sets cfg.novelSeed = item.seed so the LNS is deterministic per run.
%   Runs are independent and executed with parfor (falls back to a serial loop
%   when the Parallel Computing Toolbox is not available).

if nargin < 4 || isempty(opts), opts = struct(); end
novelDir = fileparts(fileparts(mfilename('fullpath')));
v3Dir   = fileparts(novelDir);
bdtrDir = fullfile(v3Dir, 'BDTR', 'matlab');
starDir = fullfile(v3Dir, 'STAR', 'matlab');
warnState = warning('off', 'MATLAB:dispatcher:nameConflict');
restoreWarn = onCleanup(@() warning(warnState)); %#ok<NASGU>
addpath(fullfile(v3Dir, 'shared', 'metrics'), fullfile(v3Dir, 'demo', 'matlab'), ...
    fullfile(v3Dir, 'GREEDY', 'matlab'), fullfile(novelDir, 'matlab'), '-end');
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
parfor r = 1:n
    item = items(r);
    cfg = item.cfg;
    cfg.logTrace = true;   % snapshots only; decisions are unchanged
    cfg.novelSeed = item.seed;
    switch algo
        case 'NOVEL', res = novel_sim(cfg, 'novel', opts);            m = res.metrics;
        case 'GREEDY-FLEET', res = novel_sim(cfg, 'greedy-fleet');    m = res.metrics;
        case 'GREEDY', res = greedy_sim(cfg, 'greedy');              m = res.metrics;
        case 'BDTR', res = sim(cfg, 'bdtr');         m = res.metrics;
        case 'STAR', res = sim(cfg, 'star-realloc'); m = res.metrics;
        otherwise,   error('novel_run_cases:badAlgo', 'Unknown algo "%s".', algo);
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
    peNames = fieldnames(pe);
    for pf = 1:numel(peNames)
        row.(peNames{pf}) = pe.(peNames{pf});
    end
    rows{r} = struct2table(row);
    if mod(r, 60) == 0 || r == n
        fprintf('  [%s | %s] %d/%d (%.0f s)\n', algo, item.scenario, r, n, toc(t0));
    end
end
T = vertcat(rows{:});
fprintf('  [%s | %s] %d runs (%.0f s)\n', algo, items(1).scenario, n, toc(t0));
end
