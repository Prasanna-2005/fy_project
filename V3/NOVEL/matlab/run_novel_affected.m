function run_novel_affected()
% Also writes the affected-only greedy through novel_run_cases (same columns).
novelDir = fileparts(fileparts(mfilename('fullpath')));
v3Dir = fileparts(novelDir);
addpath(fullfile(v3Dir, 'shared', 'config'));
cfgExp = experiment_config();
for e = {'attack', 'mc'}
    for s = {'small', 'large'}
        ds = load(fullfile(cfgExp.paths.datasetsDir, sprintf('%s_%s.mat', e{1}, s{1})), 'runs');
        T = novel_run_cases(ds.runs(:), 'GREEDY', cfgExp.attack.timingWindowSec, struct());
        writetable(T, fullfile(novelDir, 'results', sprintf('runs_greedy_%s_%s.csv', e{1}, s{1})));
    end
end
end
