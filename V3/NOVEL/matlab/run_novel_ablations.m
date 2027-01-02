function run_novel_ablations(experiment, scenario, nRuns)
% RUN_NOVEL_ABLATIONS  Switch each NOVEL component off and compare with the full method.
%   run_novel_ablations()                          MC small + large, first 30 runs each
%   run_novel_ablations(experiment, scenario)      one part, first 30 runs
%   run_novel_ablations(experiment, scenario, n)   first n runs (Inf = all)
%   Variants:
%     GREEDY-FLEET   whole-fleet greedy (reference, same engine)
%     NOVEL          all components on
%     NO-REGRET      regret-2 insertion off
%     NO-DROP        exhaustive remove-one-and-reinsert (ejection move) off
%     NO-SCARCITY    scarce-payload protection off
%     NO-LNS         ruin-and-recreate off
%     NO-CAPACITY    capacity term off
%     ALL-OFF        every component off (= greedy start, sanity check)
%     LNS-200MS      full method with a 200 ms LNS budget
%   Writes NOVEL/results/ablations/ablation_<variant>_<experiment>_<scenario>.csv
%   and NOVEL/results/ablations/ablation_summary_<experiment>_<scenario>.csv
%   (mean completion, difference to GREEDY-FLEET and to NOVEL, wins/ties/losses vs greedy).

if nargin == 0
    run_novel_ablations('mc', 'small');
    run_novel_ablations('mc', 'large');
    return;
end
if nargin < 3 || isempty(nRuns), nRuns = 30; end

novelDir = fileparts(fileparts(mfilename('fullpath')));
v3Dir = fileparts(novelDir);
addpath(fullfile(v3Dir, 'shared', 'config'));
cfgExp = experiment_config();
ds = load(fullfile(cfgExp.paths.datasetsDir, sprintf('%s_%s.mat', experiment, scenario)), 'runs');
items = ds.runs(:);
if isfinite(nRuns), items = items(1:min(nRuns, numel(items))); end

names = {'GREEDY-FLEET', 'NOVEL', 'NO-REGRET', 'NO-DROP', 'NO-SCARCITY', 'NO-LNS', 'NO-CAPACITY', 'ALL-OFF', 'LNS-200MS'};
outDir = fullfile(novelDir, 'results', 'ablations');
if ~exist(outDir, 'dir'), mkdir(outDir); end

comp = zeros(numel(items), numel(names));
solv = zeros(numel(items), numel(names));
for v = 1:numel(names)
    nm = names{v};
    o = struct();
    switch nm
        case 'NO-REGRET',   o.useRegret = false;
        case 'NO-DROP',     o.useDrop = false;
        case 'NO-SCARCITY', o.useScarcity = false;
        case 'NO-LNS',      o.useLNS = false;
        case 'NO-CAPACITY', o.capacityMode = 'off';
        case 'ALL-OFF',     o.useRegret = false; o.useDrop = false; o.useScarcity = false; o.useLNS = false;
        case 'LNS-200MS',   o.timeBudgetMs = 200;
    end
    if strcmp(nm, 'GREEDY-FLEET'), algo = 'GREEDY-FLEET'; else, algo = 'NOVEL'; end
    T = novel_run_cases(items, algo, cfgExp.attack.timingWindowSec, o);
    T.algorithm = repmat(string(nm), height(T), 1);
    writetable(T, fullfile(outDir, sprintf('ablation_%s_%s_%s.csv', lower(nm), experiment, scenario)));
    comp(:, v) = T.completionRate;
    solv(:, v) = T.solver_ms_median;
end

g = comp(:, 1); full = comp(:, 2);
S = table(string(names)', 100 * mean(comp, 1)', 100 * (mean(comp, 1) - mean(g))', ...
    100 * (mean(comp, 1) - mean(full))', sum(comp > g + 1e-12, 1)', sum(abs(comp - g) <= 1e-12, 1)', ...
    sum(comp < g - 1e-12, 1)', median(solv, 1)', ...
    'VariableNames', {'variant', 'completionPct', 'diffVsGreedyFleet_pp', 'diffVsNovel_pp', ...
    'winsVsGreedy', 'tiesVsGreedy', 'lossesVsGreedy', 'medianSolverMs'});
writetable(S, fullfile(outDir, sprintf('ablation_summary_%s_%s.csv', experiment, scenario)));
disp(S);
end
