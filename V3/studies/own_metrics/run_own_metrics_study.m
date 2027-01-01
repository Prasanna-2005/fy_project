function run_own_metrics_study(algo, experiment, scenario)
% RUN_OWN_METRICS_STUDY  This project's own secondary scores for the main cases.
%   run_own_metrics_study()                             every part in turn
%   run_own_metrics_study(algo, experiment, scenario)   one part, e.g.
%       ('STAR', 'mc', 'small'); algo is 'BDTR' or 'STAR'.
%   Repeats the saved main cases and writes only the own scores, plus the
%   completion rate, to results/runs_<algo>_<experiment>_<scenario>.csv.
%   See README.md for what the scores mean and why they are secondary.

if nargin == 0
    for a = {'BDTR', 'STAR'}
        for e = {'attack', 'mc'}
            for s = {'small', 'large'}
                run_own_metrics_study(a{1}, e{1}, s{1});
            end
        end
    end
    return;
end

studyDir = fileparts(mfilename('fullpath'));
v2Dir = fileparts(fileparts(studyDir));
addpath(fullfile(v2Dir, 'shared', 'config'), fullfile(v2Dir, 'studies', 'common'));
cfgExp = experiment_config();

ds = load(fullfile(cfgExp.paths.datasetsDir, sprintf('%s_%s.mat', experiment, scenario)), 'runs');
T = run_study_cases(ds.runs(:), algo, cfgExp.attack.timingWindowSec, true);
T = T(:, {'algorithm', 'scenario', 'experiment', 'strategy_code', 'strength', 'seed', ...
    'completionRate', 'priorityCompletionScore', 'completionTimeScore', ...
    'completionTimelinessScore', 'salvageFraction', 'meanPostCompTime', ...
    'queueRecoveryScore', 'queueCompositeScore'});

outDir = fullfile(studyDir, 'results');
if ~exist(outDir, 'dir'), mkdir(outDir); end
outFile = fullfile(outDir, sprintf('runs_%s_%s_%s.csv', lower(algo), experiment, scenario));
writetable(T, outFile);
fprintf('[DONE] %s (%d rows)\n', outFile, height(T));
end
