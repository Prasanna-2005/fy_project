function run_greedy(algo, experiment, scenario)
% RUN_GREEDY  Main attack and Monte Carlo cases with the greedy baseline.
%   run_greedy()                             every part in turn
%   run_greedy(algo, experiment, scenario)   one part, e.g. ('GREEDY', 'mc', 'small')
%   algo: 'GREEDY' (affected tasks only) or 'GREEDY-FLEET' (all waiting tasks).
%   Same saved missions and seeds as BDTR and STAR.
%   Writes V2/GREEDY/results/runs_<algo>_<experiment>_<scenario>.csv.

if nargin == 0
    for a = {'GREEDY', 'GREEDY-FLEET'}
        for e = {'attack', 'mc'}
            for s = {'small', 'large'}
                run_greedy(a{1}, e{1}, s{1});
            end
        end
    end
    return;
end

greedyDir = fileparts(fileparts(mfilename('fullpath')));
v2Dir = fileparts(greedyDir);
addpath(fullfile(v2Dir, 'shared', 'config'), fullfile(v2Dir, 'studies', 'common'));
cfgExp = experiment_config();
ds = load(fullfile(cfgExp.paths.datasetsDir, sprintf('%s_%s.mat', experiment, scenario)), 'runs');
T = run_study_cases(ds.runs(:), algo, cfgExp.attack.timingWindowSec);

outDir = fullfile(greedyDir, 'results');
if ~exist(outDir, 'dir'), mkdir(outDir); end
outFile = fullfile(outDir, sprintf('runs_%s_%s_%s.csv', lower(algo), experiment, scenario));
writetable(T, outFile);
fprintf('[DONE] %s (%d rows)\n', outFile, height(T));
end
