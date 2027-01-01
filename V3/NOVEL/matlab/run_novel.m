function run_novel(experiment, scenario, variant)
% RUN_NOVEL  Main attack and Monte Carlo cases with the NOVEL planner.
%   run_novel()                              every part in turn (NOVEL and GREEDY-FLEET)
%   run_novel(experiment, scenario)          one part, e.g. ('mc', 'small')
%   run_novel(experiment, scenario, variant) variant 'NOVEL' (default) or 'GREEDY-FLEET'
%   experiment: 'attack' or 'mc'.  scenario: 'small' or 'large'.
%   Same saved missions and seeds as BDTR, STAR and GREEDY.
%   GREEDY-FLEET is re-run here through novel_sim so both methods share one engine
%   and one machine; it should reproduce GREEDY/results/runs_greedy-fleet_*.csv.
%   Writes NOVEL/results/runs_<variant>_<experiment>_<scenario>.csv, with the same
%   columns as GREEDY/results.

if nargin == 0
    for v = {'NOVEL', 'GREEDY-FLEET'}
        for e = {'attack', 'mc'}
            for s = {'small', 'large'}
                run_novel(e{1}, s{1}, v{1});
            end
        end
    end
    return;
end
if nargin < 3 || isempty(variant), variant = 'NOVEL'; end

novelDir = fileparts(fileparts(mfilename('fullpath')));
v3Dir = fileparts(novelDir);
addpath(fullfile(v3Dir, 'shared', 'config'));
cfgExp = experiment_config();
ds = load(fullfile(cfgExp.paths.datasetsDir, sprintf('%s_%s.mat', experiment, scenario)), 'runs');
T = novel_run_cases(ds.runs(:), variant, cfgExp.attack.timingWindowSec, struct());

outDir = fullfile(novelDir, 'results');
if ~exist(outDir, 'dir'), mkdir(outDir); end
outFile = fullfile(outDir, sprintf('runs_%s_%s_%s.csv', lower(variant), experiment, scenario));
writetable(T, outFile);
fprintf('[DONE] %s (%d rows), mean completion %.2f%%\n', outFile, height(T), 100 * mean(T.completionRate));
end
