function run_periodic_study(algo, everySec, scenario)
% RUN_PERIODIC_STUDY  Replan on a fixed timer as well as after each failure.
%   run_periodic_study()                          every part in turn
%   run_periodic_study(algo, everySec, scenario)  one part, e.g. ('STAR-PERIODIC', 30, 'small')
%   algo: 'STAR-PERIODIC' (STAR's planner) or 'GREEDY-FLEET'. everySec: 10, 30 or 60.
%   Uses the 300 Monte Carlo missions. Nothing in the main results uses a timer.
%   Writes results/runs_<star|greedy-fleet>_<everySec>s_<scenario>.csv.

if nargin == 0
    for a = {'STAR-PERIODIC', 'GREEDY-FLEET'}
        for e = [10 30 60]
            for s = {'small', 'large'}
                run_periodic_study(a{1}, e, s{1});
            end
        end
    end
    return;
end

studyDir = fileparts(mfilename('fullpath'));
v2Dir = fileparts(fileparts(studyDir));
addpath(fullfile(v2Dir, 'shared', 'config'), fullfile(v2Dir, 'studies', 'common'));
cfgExp = experiment_config();
ds = load(fullfile(cfgExp.paths.datasetsDir, sprintf('mc_%s.mat', scenario)), 'runs');
runs = ds.runs(:);
for r = 1:numel(runs), runs(r).cfg.replanEverySec = everySec; end
T = run_study_cases(runs, algo, cfgExp.montecarlo.timingWindowSec);
T.replan_every_s = repmat(everySec, height(T), 1);

outDir = fullfile(studyDir, 'results');
if ~exist(outDir, 'dir'), mkdir(outDir); end
name = lower(erase(algo, '-PERIODIC'));
outFile = fullfile(outDir, sprintf('runs_%s_%ds_%s.csv', name, everySec, scenario));
writetable(T, outFile);
fprintf('[DONE] %s (%d rows)\n', outFile, height(T));
end
