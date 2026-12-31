function run_do_nothing_reference(experiment, scenario)
% RUN_DO_NOTHING_REFERENCE  Main cases with no reallocation after a failure.
%   run_do_nothing_reference()                       every part in turn
%   run_do_nothing_reference(experiment, scenario)   one part, e.g. ('mc', 'small')
%   Reads V2/shared/datasets; writes only
%   V2/studies/do_nothing_reference/results/runs_none_<experiment>_<scenario>.csv.

if nargin == 0
    for e = {'attack', 'mc'}
        for s = {'small', 'large'}
            run_do_nothing_reference(e{1}, s{1});
        end
    end
    return;
end

studyDir = fileparts(mfilename('fullpath'));
v2Dir = fileparts(fileparts(studyDir));
addpath(fullfile(v2Dir, 'shared', 'config'), fullfile(v2Dir, 'studies', 'common'));
cfgExp = experiment_config();

ds = load(fullfile(cfgExp.paths.datasetsDir, sprintf('%s_%s.mat', experiment, scenario)), 'runs');
T = run_study_cases(ds.runs(:), 'NONE', cfgExp.attack.timingWindowSec);

outDir = fullfile(studyDir, 'results');
if ~exist(outDir, 'dir'), mkdir(outDir); end
outFile = fullfile(outDir, sprintf('runs_none_%s_%s.csv', experiment, scenario));
writetable(T, outFile);
fprintf('[DONE] %s (%d rows)\n', outFile, height(T));
end
