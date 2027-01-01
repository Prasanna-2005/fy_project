function run_star_ablations(variantIdx, outSuffix)
%   run_star_ablations(k, suffix): run only variant k and write star_ablation_runs<suffix>.csv
%   (used to run variants in parallel matlab -batch processes).
% RUN_STAR_ABLATIONS  Execute the 4 STAR component ablations (A3, A4, A5, A7).
%
%   Paired Attack dataset across 3 strategies (Random, Balanced, Direct)
%   at strengths {0.55, 0.70} for Small and Large:
%     30 seeds x 3 strategies x 2 strengths x 2 scenarios = 360 runs/variant
%     4 variants x 360 = 1,440 total runs
%
%   Writes V2/STAR/results/ablations/star_ablation_runs.csv.

starDir = fileparts(mfilename('fullpath'));
rootDir = fileparts(fileparts(starDir));
addpath(fullfile(rootDir, 'shared', 'config'));
addpath(starDir);

w1 = warning('off', 'MATLAB:dispatcher:nameConflict');
w2 = warning('off', 'MATLAB:mpath:nameNonexistentOrNotADirectory');
cleanupWarn = onCleanup(@() restoreWarnings(w1, w2));

cfgExp = experiment_config();
dsDir  = cfgExp.paths.datasetsDir;
outDir = fullfile(cfgExp.paths.rootDir, 'STAR', 'results', 'ablations');
if ~exist(outDir, 'dir')
    mkdir(outDir);
end

% Define the 4 ablation variants (indices 1-4: A3, A4, A5, A7)
variants = { ...
    struct('name', 'A3_no_chains',            'mode', 'star-realloc',    'opts', struct('D_max', 0)), ...
    struct('name', 'A4_no_displace',          'mode', 'star-realloc',    'opts', struct('allowDisplace', false)), ...
    struct('name', 'A5_no_refine',            'mode', 'star-realloc',    'opts', struct('enableRefine', false)), ...
    struct('name', 'A7_affected_only_screen', 'mode', 'star-realloc', 'opts', struct('screenScope', 'affected')) ...
};

targetStrengths = [0.55, 0.70];
nSc    = numel(cfgExp.scenarios.names);
nStrat = numel(cfgExp.strategies);
nReps  = cfgExp.attack.nReps;
nStr   = numel(cfgExp.attack.strengths);

kIndices = [];
for kIdx = 1:nStr
    if any(abs(cfgExp.attack.strengths(kIdx) - targetStrengths) < 1e-9)
        kIndices(end+1) = kIdx; %#ok<AGROW>
    end
end
assert(numel(kIndices) == 2, 'Expected 2 matching target strengths {0.55, 0.70}.');

if nargin >= 1 && ~isempty(variantIdx)
    variants = variants(variantIdx);
end
if nargin < 2 || isempty(outSuffix)
    outSuffix = '';
end

runsPerVar = nSc * nStrat * numel(kIndices) * nReps;  % 360
totalRuns  = numel(variants) * runsPerVar;            % 1,440

% Preload datasets once
datasets = cell(1, nSc);
for scIdx = 1:nSc
    scName  = cfgExp.scenarios.names{scIdx};
    matPath = fullfile(dsDir, sprintf('attack_%s.mat', scName));
    assert(exist(matPath, 'file') == 2, 'Missing dataset: %s', matPath);
    loaded = load(matPath, 'runs');
    datasets{scIdx} = loaded.runs;
end

nCols  = 39;
rows   = cell(totalRuns, nCols);
rowIdx = 0;
queueLen = cell(totalRuns, 1);  % per-second queue lengths, one cell per CSV row

fprintf('====================================================================================\n');
fprintf('  STAR COMPONENT ABLATIONS: %d RUNS (%d variants x %d runs)\n', ...
    totalRuns, numel(variants), runsPerVar);
fprintf('====================================================================================\n');
tic;

clear sim;
for vIdx = 1:numel(variants)
    vDef = variants{vIdx};
    vStartRow = rowIdx;
    for scIdx = 1:nSc
        scName = cfgExp.scenarios.names{scIdx};
        runs   = datasets{scIdx};
        for sIdx = 1:nStrat
            for kIdx = kIndices
                for rIdx = 1:nReps
                    item = runs(rIdx, sIdx, kIdx);
                    assert(ismember(item.seed, cfgExp.attack.seeds), 'Unexpected seed.');
                    assert(item.cfg.sim.includeTravel == true, 'Expected includeTravel == true.');

                    cfgRun = item.cfg;
                    cfgRun.logTrace = true;  % per-second record; decisions are unchanged
                    res = sim(cfgRun, vDef.mode, vDef.opts);
                    [m, queueLen{rowIdx + 1}] = official_metrics(res, cfgRun);

                    nT = numel(res.tasks);
                    unfinishedRate = sum(~strcmp({res.tasks.status}, 'complete') & ...
                                         ~strcmp({res.tasks.status}, 'failed')) / nT;
                    assert(abs(m.completionRate + m.failedRate + unfinishedRate - 1) < 1e-9, ...
                        'run_star_ablations:outcomeSum', ...
                        'Outcome conservation failed on %s %s/%s/%.2f seed %d.', ...
                        vDef.name, scName, item.strategyCode, item.strength, item.seed);

                    rowIdx = rowIdx + 1;
                    rows(rowIdx, :) = { ...
                        string(vDef.name), string(item.scenario), "ablation", ...
                        string(item.strategyLabel), string(item.strategyCode), ...
                        item.strength, item.realisedSlots, item.runIndex, ...
                        item.seed, item.instanceSeed, item.attackSeed, ...
                        cfgExp.attack.timingWindowSec(1), cfgExp.attack.timingWindowSec(2), ...
                        m.feasibilityRate, m.completionRate, m.failedRate, unfinishedRate, ...
                        m.reallocationCount, m.preemptionCount, m.meanCompletionTime, ...
                        m.R_task, m.R_time, m.CRI, m.T_recover, m.T_recover_w5, m.T_recover_w20, ...
                        m.nSalvaged, m.thetaMeanPostFail, ...
                        m.nCompleted, m.nImpossible, m.nDeadlineMiss, m.nUnfinished, m.completionRateFeasible, ...
                        m.solver_ms_median, m.solver_ms_p95, ...
                        m.screened_count, m.displaced_count, string(vDef.mode), string(vDef.name) ...
                    };
                end
            end
        end
    end
    fprintf('  [%-24s] completed %d/%d runs (%.1fs elapsed)\n', ...
        vDef.name, rowIdx - vStartRow, totalRuns, toc);
end

varNames = {'algorithm', 'scenario', 'experiment', 'strategy_label', 'strategy_code', ...
    'strength', 'realised_slots', 'run_index', 'seed', 'instance_seed', 'attack_seed', ...
    'timing_window_min_s', 'timing_window_max_s', ...
    'feasibilityRate', 'completionRate', 'failedRate', 'unfinishedRate', ...
    'reallocationCount', 'preemptionCount', 'meanCompletionTime', ...
    'R_task', 'R_time', 'CRI', 'T_recover', 'T_recover_w5', 'T_recover_w20', ...
    'nSalvaged', 'thetaMeanPostFail', ...
    'nCompleted', 'nImpossible', 'nDeadlineMiss', 'nUnfinished', 'completionRateFeasible', ...
    'solver_ms_median', 'solver_ms_p95', ...
    'screened_count', 'displaced_count', 'mode', 'variant'};

resultsTable = cell2table(rows, 'VariableNames', varNames);
csvPath = fullfile(outDir, ['star_ablation_runs', outSuffix, '.csv']);
writetable(resultsTable, csvPath);
save(fullfile(outDir, ['star_ablation_queue_lengths', outSuffix, '.mat']), 'queueLen');
fprintf('Saved %d rows to %s\n\n', height(resultsTable), csvPath);
end

function restoreWarnings(w1, w2)
    warning(w1);
    warning(w2);
end
