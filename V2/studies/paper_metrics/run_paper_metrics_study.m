function run_paper_metrics_study(algo, experiment, scenario)
% RUN_PAPER_METRICS_STUDY  Exact BDTR-paper metrics for the main experiments.
%   run_paper_metrics_study()                             every part in turn
%   run_paper_metrics_study(algo, experiment, scenario)   one part, e.g.
%       ('STAR', 'mc', 'small'); algo is 'BDTR', 'STAR' or 'NONE'.
%
%   Why rerun: Eqs. 1-4 and 6 need every UAV's queue length at every tick, and
%   the saved CSVs do not contain it. The runs are deterministic, so each BDTR and
%   STAR rerun is checked column by column against the saved main CSV and the
%   script stops on any difference (solver times excluded).
%   Reads V2/shared/datasets and the main results; writes only
%   V2/studies/paper_metrics/results/runs_<algo>_<experiment>_<scenario>.csv.

if nargin == 0
    for a = {'BDTR', 'STAR', 'NONE'}
        for e = {'attack', 'mc'}
            for s = {'small', 'large'}
                run_paper_metrics_study(a{1}, e{1}, s{1});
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
T = run_study_cases(ds.runs(:), algo, cfgExp.attack.timingWindowSec);

if ~strcmp(algo, 'NONE')
    names = struct('BDTR', 'bdtr', 'STAR', 'star_realloc');
    folders = struct('attack', 'attack', 'mc', 'montecarlo');
    saved = readtable(fullfile(v2Dir, algo, 'results', folders.(experiment), ...
        sprintf('%s_%s_runs.csv', names.(algo), experiment)), 'TextType', 'string');
    saved = saved(saved.scenario == scenario, :);
    keys = {'strategy_code', 'strength', 'seed'};
    A = sortrows(T, keys); B = sortrows(saved, keys);
    assert(height(A) == height(B), 'Row count differs from the saved CSV.');
    checked = 0;
    for v = B.Properties.VariableNames
        c = v{1};
        if startsWith(c, 'solver_') || ~ismember(c, A.Properties.VariableNames) || ~isnumeric(B.(c)), continue; end
        gap = max(abs(A.(c) - B.(c)));
        assert(gap < 1e-9, 'Column %s differs from the saved CSV by %g.', c, gap);
        checked = checked + 1;
    end
    fprintf('[PASS] %s %s %s: %d runs match the saved CSV on %d numeric columns.\n', ...
        algo, experiment, scenario, height(A), checked);
end

outDir = fullfile(studyDir, 'results');
if ~exist(outDir, 'dir'), mkdir(outDir); end
outFile = fullfile(outDir, sprintf('runs_%s_%s_%s.csv', lower(algo), experiment, scenario));
writetable(T, outFile);
fprintf('[DONE] %s (%d rows)\n', outFile, height(T));
end
