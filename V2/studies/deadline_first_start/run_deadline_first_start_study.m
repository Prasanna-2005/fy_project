function run_deadline_first_start_study(taskName)
% RUN_DEADLINE_FIRST_START_STUDY  Robustness study: deadline-first start for BDTR & STAR.
%   This is a sensitivity check, not a separate reallocation strategy.
%   Writes CSVs and summary.txt to V2/studies/deadline_first_start/results/
%   and figures to V2/studies/deadline_first_start/plots/.
%
%   run_deadline_first_start_study()                       run the full study sequentially
%   run_deadline_first_start_study('all')                  same as above
%   run_deadline_first_start_study('summarize')            regenerate summary and plots
%   run_deadline_first_start_study('merge_and_summarize')  merge shards, then summarize
%   Individual parts (can run in separate MATLAB processes):
%     'bdtr_attack' | 'bdtr_mc' | 'star_attack_small' | 'star_attack_large' |
%     'star_mc_small' | 'star_mc_large'

studyDir = fileparts(mfilename('fullpath'));
rootDir = fileparts(fileparts(studyDir));
starDir = fullfile(rootDir, 'STAR', 'matlab');
bdtrDir = fullfile(rootDir, 'BDTR', 'matlab');
outDir  = fullfile(studyDir, 'results');
if ~exist(outDir, 'dir'), mkdir(outDir); end

if nargin < 1 || isempty(taskName)
    taskName = 'all';
end

addpath(fullfile(rootDir, 'shared', 'config'));
addpath(fullfile(rootDir, 'shared', 'metrics'));
w1 = warning('off', 'MATLAB:dispatcher:nameConflict');
w2 = warning('off', 'MATLAB:mpath:nameNonexistentOrNotADirectory');
cleanupWarn = onCleanup(@() restoreW(w1, w2)); %#ok<NASGU>

cfgExp = experiment_config();
dsDir  = cfgExp.paths.datasetsDir;

switch lower(taskName)
    case 'all'
        parts = {'bdtr_attack', 'bdtr_mc', 'star_attack_small', 'star_attack_large', ...
                 'star_mc_small', 'star_mc_large', 'merge_and_summarize'};
        for pIdx = 1:numel(parts)
            run_deadline_first_start_study(parts{pIdx});
        end

    case 'bdtr_attack'
        selectAlgorithm(bdtrDir, starDir); clear sim;
        T = runAttack('BDTR', 'bdtr', {'small', 'large'}, dsDir, cfgExp);
        writetable(T, fullfile(outDir, 'bdtr_attack_runs.csv'));
        fprintf('[DONE] bdtr_attack (%d rows)\n', height(T));

    case 'bdtr_mc'
        selectAlgorithm(bdtrDir, starDir); clear sim;
        T = runMC('BDTR', 'bdtr', {'small', 'large'}, dsDir, cfgExp);
        writetable(T, fullfile(outDir, 'bdtr_mc_runs.csv'));
        fprintf('[DONE] bdtr_mc (%d rows)\n', height(T));

    case 'star_attack_small'
        selectAlgorithm(starDir, bdtrDir); clear sim;
        T = runAttack('STAR', 'star-realloc', {'small'}, dsDir, cfgExp);
        writetable(T, fullfile(outDir, 'shard_star_attack_small.csv'));
        fprintf('[DONE] star_attack_small (%d rows)\n', height(T));

    case 'star_attack_large'
        selectAlgorithm(starDir, bdtrDir); clear sim;
        T = runAttack('STAR', 'star-realloc', {'large'}, dsDir, cfgExp);
        writetable(T, fullfile(outDir, 'shard_star_attack_large.csv'));
        fprintf('[DONE] star_attack_large (%d rows)\n', height(T));

    case 'star_mc_small'
        selectAlgorithm(starDir, bdtrDir); clear sim;
        T = runMC('STAR', 'star-realloc', {'small'}, dsDir, cfgExp);
        writetable(T, fullfile(outDir, 'shard_star_mc_small.csv'));
        fprintf('[DONE] star_mc_small (%d rows)\n', height(T));

    case 'star_mc_large'
        selectAlgorithm(starDir, bdtrDir); clear sim;
        T = runMC('STAR', 'star-realloc', {'large'}, dsDir, cfgExp);
        writetable(T, fullfile(outDir, 'shard_star_mc_large.csv'));
        fprintf('[DONE] star_mc_large (%d rows)\n', height(T));

    case 'merge_and_summarize'
        Tsa = [readtable(fullfile(outDir, 'shard_star_attack_small.csv')); ...
               readtable(fullfile(outDir, 'shard_star_attack_large.csv'))];
        writetable(Tsa, fullfile(outDir, 'star_realloc_attack_runs.csv'));
        Tsm = [readtable(fullfile(outDir, 'shard_star_mc_small.csv')); ...
               readtable(fullfile(outDir, 'shard_star_mc_large.csv'))];
        writetable(Tsm, fullfile(outDir, 'star_realloc_mc_runs.csv'));
        delete(fullfile(outDir, 'shard_star_*.csv'));
        summarizeAndPlotDeadline(rootDir, outDir, cfgExp);

    case 'summarize'
        summarizeAndPlotDeadline(rootDir, outDir, cfgExp);

    otherwise
        error('Unknown taskName: %s', taskName);
end
end

function T = runAttack(algoLabel, modeStr, scNames, dsDir, cfgExp)
isStar = strcmp(algoLabel, 'STAR');
nCols = 36 + 5 * isStar;
nStrat = numel(cfgExp.strategies);
nStr   = numel(cfgExp.attack.strengths);
nReps  = cfgExp.attack.nReps;
totalRuns = numel(scNames) * nStrat * nStr * nReps;
rows = cell(totalRuns, nCols);
rowIdx = 0;
t0 = tic;
for scIdx = 1:numel(scNames)
    scName = scNames{scIdx};
    loaded = load(fullfile(dsDir, sprintf('attack_%s.mat', scName)), 'runs');
    runs = loaded.runs;
    for sIdx = 1:nStrat
        for kIdx = 1:nStr
            for rIdx = 1:nReps
                item = runs(rIdx, sIdx, kIdx);
                cfg = item.cfg;
                cfg.initMode = 'deadline';
                cfg.logTrace = true;
                res = sim(cfg, modeStr);
                m = official_metrics(res, cfg);
                nT = numel(res.tasks);
                unfinishedRate = sum(~strcmp({res.tasks.status}, 'complete') & ~strcmp({res.tasks.status}, 'failed')) / nT;
                rowIdx = rowIdx + 1;
                baseRow = { ...
                    string(algoLabel), string(item.scenario), "attack", ...
                    string(item.strategyLabel), string(item.strategyCode), ...
                    item.strength, item.realisedSlots, item.runIndex, ...
                    item.seed, item.instanceSeed, item.attackSeed, ...
                    cfgExp.attack.timingWindowSec(1), cfgExp.attack.timingWindowSec(2), ...
                    m.feasibilityRate, m.completionRate, m.failedRate, unfinishedRate, ...
                    m.reallocationCount, m.preemptionCount, m.meanCompletionTime, ...
                    m.R_task, m.R_time, m.CRI, m.T_recover, m.T_recover_w5, m.T_recover_w20, ...
                    m.nSalvaged, m.thetaMeanPostFail, ...
                    m.overloadExecSteps, m.overloadUavSteps, m.overloadActivations, ...
                    m.nCompleted, m.nImpossible, m.nDeadlineMiss, m.nUnfinished, m.completionRateFeasible};
                if isStar
                    rows(rowIdx, :) = [baseRow, {m.solver_ms_median, m.solver_ms_p95, m.screened_count, m.displaced_count, string(modeStr)}];
                else
                    rows(rowIdx, :) = baseRow;
                end
            end
        end
        fprintf('  [%s attack | %s | %-8s] %d/%d (%.1fs)\n', algoLabel, scName, cfgExp.strategies(sIdx).label, rowIdx, totalRuns, toc(t0));
    end
end
T = cell2table(rows, 'VariableNames', colNames(isStar));
end

function T = runMC(algoLabel, modeStr, scNames, dsDir, cfgExp)
isStar = strcmp(algoLabel, 'STAR');
nCols = 36 + 5 * isStar;
nRuns = cfgExp.montecarlo.nRuns;
totalRuns = numel(scNames) * nRuns;
rows = cell(totalRuns, nCols);
rowIdx = 0;
t0 = tic;
for scIdx = 1:numel(scNames)
    scName = scNames{scIdx};
    loaded = load(fullfile(dsDir, sprintf('mc_%s.mat', scName)), 'runs');
    runs = loaded.runs;
    for rIdx = 1:nRuns
        item = runs(rIdx);
        cfg = item.cfg;
        cfg.initMode = 'deadline';
        cfg.logTrace = true;
        res = sim(cfg, modeStr);
        m = official_metrics(res, cfg);
        nT = numel(res.tasks);
        unfinishedRate = sum(~strcmp({res.tasks.status}, 'complete') & ~strcmp({res.tasks.status}, 'failed')) / nT;
        rowIdx = rowIdx + 1;
        baseRow = { ...
            string(algoLabel), string(item.scenario), "montecarlo", ...
            string(item.strategyLabel), string(item.strategyCode), ...
            item.strength, item.realisedSlots, item.runIndex, ...
            item.seed, item.instanceSeed, item.attackSeed, ...
            cfgExp.montecarlo.timingWindowSec(1), cfgExp.montecarlo.timingWindowSec(2), ...
            m.feasibilityRate, m.completionRate, m.failedRate, unfinishedRate, ...
            m.reallocationCount, m.preemptionCount, m.meanCompletionTime, ...
            m.R_task, m.R_time, m.CRI, m.T_recover, m.T_recover_w5, m.T_recover_w20, ...
            m.nSalvaged, m.thetaMeanPostFail, ...
            m.overloadExecSteps, m.overloadUavSteps, m.overloadActivations, ...
            m.nCompleted, m.nImpossible, m.nDeadlineMiss, m.nUnfinished, m.completionRateFeasible};
        if isStar
            rows(rowIdx, :) = [baseRow, {m.solver_ms_median, m.solver_ms_p95, m.screened_count, m.displaced_count, string(modeStr)}];
        else
            rows(rowIdx, :) = baseRow;
        end
        if mod(rIdx, 75) == 0 || rIdx == nRuns
            fprintf('  [%s mc | %s] %d/%d (%.1fs)\n', algoLabel, scName, rowIdx, totalRuns, toc(t0));
        end
    end
end
T = cell2table(rows, 'VariableNames', colNames(isStar));
end

function vn = colNames(isStar)
vn = {'algorithm', 'scenario', 'experiment', 'strategy_label', 'strategy_code', ...
    'strength', 'realised_slots', 'run_index', 'seed', 'instance_seed', 'attack_seed', ...
    'timing_window_min_s', 'timing_window_max_s', ...
    'feasibilityRate', 'completionRate', 'failedRate', 'unfinishedRate', ...
    'reallocationCount', 'preemptionCount', 'meanCompletionTime', ...
    'R_task', 'R_time', 'CRI', 'T_recover', 'T_recover_w5', 'T_recover_w20', ...
    'nSalvaged', 'thetaMeanPostFail', ...
    'overloadExecSteps', 'overloadUavSteps', 'overloadActivations', ...
    'nCompleted', 'nImpossible', 'nDeadlineMiss', 'nUnfinished', 'completionRateFeasible'};
if isStar
    vn = [vn, {'solver_ms_median', 'solver_ms_p95', 'screened_count', 'displaced_count', 'mode'}];
end
end

function summarizeAndPlotDeadline(rootDir, outDir, cfgExp)
% Load deadline-first start results
TbA = readtable(fullfile(outDir, 'bdtr_attack_runs.csv'));
TsA = readtable(fullfile(outDir, 'star_realloc_attack_runs.csv'));
TbM = readtable(fullfile(outDir, 'bdtr_mc_runs.csv'));
TsM = readtable(fullfile(outDir, 'star_realloc_mc_runs.csv'));

% Load original priority-start results for side-by-side comparison
ObA = readtable(fullfile(rootDir, 'BDTR', 'results', 'attack', 'bdtr_attack_runs.csv'));
OsA = readtable(fullfile(rootDir, 'STAR', 'results', 'attack', 'star_realloc_attack_runs.csv'));
ObM = readtable(fullfile(rootDir, 'BDTR', 'results', 'montecarlo', 'bdtr_mc_runs.csv'));
OsM = readtable(fullfile(rootDir, 'STAR', 'results', 'montecarlo', 'star_realloc_mc_runs.csv'));

% Verify identical nImpossible and 0 unfinished
assert(isequal(TbA.nImpossible, TsA.nImpossible), 'Deadline-first Attack nImpossible mismatch!');
assert(isequal(TbM.nImpossible, TsM.nImpossible), 'Deadline-first MC nImpossible mismatch!');
assert(all(TbA.nUnfinished == 0) && all(TsA.nUnfinished == 0) && all(TbM.nUnfinished == 0) && all(TsM.nUnfinished == 0), 'Unexpected unfinished tasks');

logFile = fullfile(outDir, 'summary.txt');
fid = fopen(logFile, 'w');
c = onCleanup(@() fclose(fid)); %#ok<NASGU>
pr = @(varargin) fprintfBoth(fid, varargin{:});

pr('==============================================================================================================\n');
pr('  DEADLINE-FIRST START ROBUSTNESS STUDY: BDTR vs. STAR (and comparison vs. Priority start)\n');
pr('==============================================================================================================\n\n');

scenarios = {'small', 'large'};
strats = {'random', 'balanced', 'directed'};
stratLbls = {'Random', 'Balanced', 'Direct'};
strengths = [0.40, 0.55, 0.70];

for si = 1:2
    sc = scenarios{si};
    pr('--- ATTACK: %s (30 paired seeds per cell) ---\n', upper(sc));
    pr('  Dead = deadline-first start; Pri = priority start; B = BDTR; S = STAR.\n');
    pr('  Strategy | Str  | Dead Comp%% (B/S)  | Dead dCmp | Pri Comp%% (B / S) | Pri dComp | dMargin | Dead Feas%%(B/S)   | Dead W/T/L| Imp | Miss (B / S)\n');
    pr('  ----------------------------------------------------------------------------------------------------------------------------------------------\n');
    for st = 1:3
        for k = 1:3
            m = strcmpi(TbA.scenario, sc) & strcmpi(TbA.strategy_code, strats{st}) & abs(TbA.strength - strengths(k)) < 1e-6;
            eb = 100*mean(TbA.completionRate(m)); es = 100*mean(TsA.completionRate(m));
            ob = 100*mean(ObA.completionRate(m)); os = 100*mean(OsA.completionRate(m));
            efB = 100*mean(TbA.completionRateFeasible(m)); efS = 100*mean(TsA.completionRateFeasible(m));
            d = TsA.completionRate(m) - TbA.completionRate(m);
            w = sum(d > 1e-12); t = sum(abs(d) <= 1e-12); l = sum(d < -1e-12);
            pr('  %-8s | %.2f | %5.2f / %5.2f     |   +%5.2f  | %5.2f / %5.2f     |   +%5.2f  | %+6.2f  | %5.2f / %5.2f     | %2d/%2d/%2d  | %3d | %4d / %4d\n', ...
                stratLbls{st}, strengths(k), eb, es, es-eb, ob, os, os-ob, (es-eb)-(os-ob), efB, efS, w, t, l, sum(TbA.nImpossible(m)), sum(TbA.nDeadlineMiss(m)), sum(TsA.nDeadlineMiss(m)));
        end
    end
    mAll = strcmpi(TbA.scenario, sc);
    eb = 100*mean(TbA.completionRate(mAll)); es = 100*mean(TsA.completionRate(mAll));
    ob = 100*mean(ObA.completionRate(mAll)); os = 100*mean(OsA.completionRate(mAll));
    efB = 100*mean(TbA.completionRateFeasible(mAll)); efS = 100*mean(TsA.completionRateFeasible(mAll));
    d = TsA.completionRate(mAll) - TbA.completionRate(mAll);
    pr('  ----------------------------------------------------------------------------------------------------------------------------------------------\n');
    pr('  All      |      | %5.2f / %5.2f     |   +%5.2f  | %5.2f / %5.2f     |   +%5.2f  | %+6.2f  | %5.2f / %5.2f     | %3d/%2d/%2d | %3d | %4d / %4d\n\n', ...
        eb, es, es-eb, ob, os, os-ob, (es-eb)-(os-ob), efB, efS, sum(d>1e-12), sum(abs(d)<=1e-12), sum(d<-1e-12), sum(TbA.nImpossible(mAll)), sum(TbA.nDeadlineMiss(mAll)), sum(TsA.nDeadlineMiss(mAll)));
end

pr('--- MONTE CARLO (300 paired seeds per scenario, Random @ 0.55) ---\n');
for si = 1:2
    sc = scenarios{si};
    m = strcmpi(TbM.scenario, sc);
    eb = 100*mean(TbM.completionRate(m)); ebsd = 100*std(TbM.completionRate(m));
    es = 100*mean(TsM.completionRate(m)); essd = 100*std(TsM.completionRate(m));
    ob = 100*mean(ObM.completionRate(m)); obsd = 100*std(ObM.completionRate(m));
    os = 100*mean(OsM.completionRate(m)); ossd = 100*std(OsM.completionRate(m));
    efB = 100*mean(TbM.completionRateFeasible(m)); efS = 100*mean(TsM.completionRateFeasible(m));
    d = TsM.completionRate(m) - TbM.completionRate(m);
    w = sum(d > 1e-12); t = sum(abs(d) <= 1e-12); l = sum(d < -1e-12);
    pr('  %s:\n', upper(sc));
    pr('    Deadline-first Comp%%: BDTR %.2f +- %.2f vs STAR %.2f +- %.2f | margin %+.2f pp | W/T/L = %d/%d/%d\n', eb, ebsd, es, essd, es-eb, w, t, l);
    pr('    Priority Comp%%: BDTR %.2f +- %.2f vs STAR %.2f +- %.2f | margin %+.2f pp | deltaMargin = %+.2f pp\n', ob, obsd, os, ossd, os-ob, (es-eb)-(os-ob));
    pr('    Deadline-first Feas%%: BDTR %.2f vs STAR %.2f\n', efB, efS);
    pr('    Deadline-first Failure causes: impossible %d (both) | deadline miss BDTR %d vs STAR %d | unfinished 0\n', sum(TbM.nImpossible(m)), sum(TbM.nDeadlineMiss(m)), sum(TsM.nDeadlineMiss(m)));
    pr('    Deadline-first STAR solver ms: median %.2f, p95 %.2f\n\n', median(TsM.solver_ms_median(m)), median(TsM.solver_ms_p95(m)));
end

% Generate comparison plots in the study's plots/ folder
plotDir = fullfile(fileparts(outDir), 'plots');
if ~exist(plotDir, 'dir'), mkdir(plotDir); end
makeDeadlinePlots(TbA, TsA, TbM, TsM, ObA, OsA, ObM, OsM, plotDir);
end

function makeDeadlinePlots(TbA, TsA, TbM, TsM, ObA, OsA, ObM, OsM, plotDir)
% Plot 1: Deadline-first vs Priority completion rate side-by-side (Attack + MC)
fig = figure('Visible', 'off', 'Position', [100 100 1200 520], 'Color', 'w');
try fig.Theme = 'light'; catch, end
tl = tiledlayout(1, 2, 'TileSpacing', 'compact', 'Padding', 'compact');
scenarios = {'small', 'large'};
labels = {'Rand 40','Rand 55','Rand 70','Bal 40','Bal 55','Bal 70','Dir 40','Dir 55','Dir 70','MC 55'};
strats = {'random','balanced','directed'};
strs = [0.40 0.55 0.70];
for si = 1:2
    sc = scenarios{si};
    ax = nexttile(tl);
    vals = zeros(10, 4); % [Pri-BDTR, Deadline-BDTR, Pri-STAR, Deadline-STAR]
    idx = 0;
    for st = 1:3
        for k = 1:3
            idx = idx + 1;
            m = strcmpi(TbA.scenario, sc) & strcmpi(TbA.strategy_code, strats{st}) & abs(TbA.strength - strs(k)) < 1e-6;
            vals(idx, :) = 100 * [mean(ObA.completionRate(m)), mean(TbA.completionRate(m)), mean(OsA.completionRate(m)), mean(TsA.completionRate(m))];
        end
    end
    mM = strcmpi(TbM.scenario, sc);
    vals(10, :) = 100 * [mean(ObM.completionRate(mM)), mean(TbM.completionRate(mM)), mean(OsM.completionRate(mM)), mean(TsM.completionRate(mM))];
    b = bar(ax, vals, 'grouped');
    b(1).FaceColor = [0.75 0.35 0.35]; b(2).FaceColor = [0.90 0.60 0.30];
    b(3).FaceColor = [0.20 0.45 0.75]; b(4).FaceColor = [0.15 0.65 0.55];
    set(ax, 'XTick', 1:10, 'XTickLabel', labels, 'XTickLabelRotation', 30);
    ylim(ax, [40 100]); grid(ax, 'on');
    ylabel(ax, 'Completion Rate (%)', 'FontWeight', 'bold');
    title(ax, sprintf('%s Scenario', upper(sc)), 'FontWeight', 'bold');
    if si == 1
        legend(ax, {'BDTR (Priority)', 'BDTR (Deadline-first)', 'STAR (Priority)', 'STAR (Deadline-first)'}, 'Location', 'southwest');
    end
end
title(tl, 'Initial Allocation Robustness: Priority Start vs. Deadline-first Start (BDTR vs. STAR)', 'FontWeight', 'bold', 'FontSize', 13);
exportgraphics(fig, fullfile(plotDir, 'deadline_vs_priority_completion.png'), 'Resolution', 300);
close(fig);

% Plot 2: Deadline-first Failure Causes (Attack + MC)
fig2 = figure('Visible', 'off', 'Position', [100 100 1100 460], 'Color', 'w');
try fig2.Theme = 'light'; catch, end
tl2 = tiledlayout(1, 2, 'TileSpacing', 'compact', 'Padding', 'compact');
for si = 1:2
    sc = scenarios{si};
    ax = nexttile(tl2);
    mA = strcmpi(TbA.scenario, sc); mM = strcmpi(TbM.scenario, sc);
    rowVals = zeros(4, 3); % [Completed, Impossible, DeadlineMiss]
    tots = {TbA(mA,:), TsA(mA,:), TbM(mM,:), TsM(mM,:)};
    for r = 1:4
        T = tots{r};
        tot = T.nCompleted + T.nImpossible + T.nDeadlineMiss + T.nUnfinished;
        rowVals(r, :) = 100 * [mean(T.nCompleted./tot), mean(T.nImpossible./tot), mean(T.nDeadlineMiss./tot)];
    end
    b = bar(ax, rowVals, 'stacked');
    b(1).FaceColor = [0.22 0.62 0.42];
    b(2).FaceColor = [0.55 0.55 0.58];
    b(3).FaceColor = [0.85 0.35 0.30];
    set(ax, 'XTick', 1:4, 'XTickLabel', {'Attack BDTR','Attack STAR','MC BDTR','MC STAR'});
    ylim(ax, [0 100]); grid(ax, 'on');
    ylabel(ax, 'Share of Tasks (%)', 'FontWeight', 'bold');
    title(ax, sprintf('%s Scenario (Deadline-first Start)', upper(sc)), 'FontWeight', 'bold');
    if si == 1
        legend(ax, {'Completed', 'Impossible (data-only)', 'Deadline miss'}, 'Location', 'southoutside', 'Orientation', 'horizontal');
    end
end
title(tl2, 'Task Outcomes under Deadline-first Start', 'FontWeight', 'bold', 'FontSize', 13);
exportgraphics(fig2, fullfile(plotDir, 'deadline_failure_causes.png'), 'Resolution', 300);
close(fig2);
fprintf('Saved deadline-first start plots to %s\n', plotDir);
end

function fprintfBoth(fid, varargin)
fprintf(varargin{:});
fprintf(fid, varargin{:});
end

function restoreW(w1, w2)
warning(w1.state, w1.identifier);
warning(w2.state, w2.identifier);
end

function selectAlgorithm(useDir, otherDir)
if any(strcmpi(strsplit(path, pathsep), otherDir))
    rmpath(otherDir);
end
addpath(useDir);
end
