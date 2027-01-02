function novel_tune_lns()
% Tuning-only sweep (seeds 3001-3030): LNS budget and removal size.
addpath('NOVEL/tuning');
novelDir = fullfile(pwd, 'NOVEL');
addpath(fullfile(novelDir, 'matlab'));
names = {'greedy', 'b50', 'b100', 'b200', 'b500', 'b200-k3-10', 'b500-k3-10', 'b500-k2-8'};
opts = {struct(), struct('timeBudgetMs', 50), struct('timeBudgetMs', 100), struct('timeBudgetMs', 200), ...
    struct('timeBudgetMs', 500), struct('timeBudgetMs', 200, 'lnsRemoveMin', 3, 'lnsRemoveMax', 10), ...
    struct('timeBudgetMs', 500, 'lnsRemoveMin', 3, 'lnsRemoveMax', 10), struct('timeBudgetMs', 500, 'lnsRemoveMax', 8)};
for sc = {'small', 'large'}
    items = novel_tuning_items(sc{1}, 3001:3030);
    C = zeros(numel(items), numel(names)); S = C;
    for v = 1:numel(names)
        if v == 1, algo = 'GREEDY-FLEET'; else, algo = 'NOVEL'; end
        T = novel_run_cases(items, algo, [0 0], opts{v});
        C(:, v) = T.completionRate; S(:, v) = T.solver_ms_median;
        fprintf('%s %s done %.3f\n', sc{1}, names{v}, 100 * mean(C(:, v)));
    end
    out = array2table([C, (1:numel(items))' + 3000], 'VariableNames', [names, {'seed'}]);
    writetable(out, fullfile(novelDir, 'tuning', sprintf('tune_lns_%s.csv', sc{1})));
    out2 = array2table([S, (1:numel(items))' + 3000], 'VariableNames', [names, {'seed'}]);
    writetable(out2, fullfile(novelDir, 'tuning', sprintf('tune_lns_solverms_%s.csv', sc{1})));
end
fprintf('TUNE_DONE\n');
end
