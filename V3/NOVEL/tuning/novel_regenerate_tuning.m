function novel_regenerate_tuning()
% NOVEL_REGENERATE_TUNING  Rebuild the tuning CSVs on tuning seeds 3001-3030 only.
%   Writes NOVEL/tuning/regenerated/tune_variants_<sc>.csv, tune_drop_<sc>.csv and
%   tune_lns_<sc>.csv (+ solver-time files), with the same columns as the saved
%   files, and prints the largest absolute difference to the saved file.
%   The original configuration of the 'k10' column was not recorded. It is
%   regenerated here as lnsRemoveMax = 10, following the naming of the later
%   LNS sweep; this column may not reproduce the saved one.
%   Run from the V3 folder: addpath('NOVEL/tuning'); novel_regenerate_tuning
here = fileparts(mfilename('fullpath'));
addpath(here, fullfile(fileparts(here), 'matlab'));
outDir = fullfile(here, 'regenerated');
if ~exist(outDir, 'dir'), mkdir(outDir); end

sets = { ...
  'tune_variants', {'greedy', 'base', 'lns200', 'lns500', 'noLNS', 'noScar', 'noRegret', 'noCap', 'scar5', 'scar60', 'k10'}, ...
    {struct(), struct(), struct('timeBudgetMs', 200), struct('timeBudgetMs', 500), struct('useLNS', false), ...
     struct('useScarcity', false), struct('useRegret', false), struct('capacityMode', 'off'), ...
     struct('scarcityWeight', 5), struct('scarcityWeight', 60), struct('lnsRemoveMax', 10)}; ...
  'tune_drop', {'greedy', 'nobudget', 'b40', 'b80', 'b40-slack', 'b40-long', 'b40-late', 'b80-slack', 'b80-long'}, ...
    {struct(), struct(), struct('dropBudgetMs', 40), struct('dropBudgetMs', 80), ...
     struct('dropBudgetMs', 40, 'dropOrder', 'slack'), struct('dropBudgetMs', 40, 'dropOrder', 'long'), ...
     struct('dropBudgetMs', 40, 'dropOrder', 'late'), struct('dropBudgetMs', 80, 'dropOrder', 'slack'), ...
     struct('dropBudgetMs', 80, 'dropOrder', 'long')}; ...
  'tune_lns', {'greedy', 'b50', 'b100', 'b200', 'b500', 'b200-k3-10', 'b500-k3-10', 'b500-k2-8'}, ...
    {struct(), struct('timeBudgetMs', 50), struct('timeBudgetMs', 100), struct('timeBudgetMs', 200), ...
     struct('timeBudgetMs', 500), struct('timeBudgetMs', 200, 'lnsRemoveMin', 3, 'lnsRemoveMax', 10), ...
     struct('timeBudgetMs', 500, 'lnsRemoveMin', 3, 'lnsRemoveMax', 10), struct('timeBudgetMs', 500, 'lnsRemoveMax', 8)} };

for sIdx = 1:size(sets, 1)
  for sc = {'small', 'large'}
    names = sets{sIdx, 2}; opts = sets{sIdx, 3};
    items = novel_tuning_items(sc{1}, 3001:3030);
    C = zeros(numel(items), numel(names)); S = C;
    for v = 1:numel(names)
        if v == 1, algo = 'GREEDY-FLEET'; else, algo = 'NOVEL'; end
        T = novel_run_cases(items, algo, [0 0], opts{v});
        C(:, v) = T.completionRate; S(:, v) = T.solver_ms_median;
    end
    seeds = (3001:3030)';
    outFile = fullfile(outDir, sprintf('%s_%s.csv', sets{sIdx, 1}, sc{1}));
    writetable(array2table([C, seeds], 'VariableNames', [names, {'seed'}]), outFile);
    if strcmp(sets{sIdx, 1}, 'tune_lns')
        writetable(array2table([S, seeds], 'VariableNames', [names, {'seed'}]), ...
            fullfile(outDir, sprintf('tune_lns_solverms_%s.csv', sc{1})));
    end
    saved = fullfile(here, sprintf('%s_%s.csv', sets{sIdx, 1}, sc{1}));
    if exist(saved, 'file')
        old = readtable(saved);
        d = max(abs(old{:, names} - C), [], 'all');
        fprintf('%s_%s: max |new - saved| = %.6g; means %%:', sets{sIdx, 1}, sc{1}, d);
        fprintf(' %.3f', 100 * mean(C, 1)); fprintf('\n');
    end
  end
end
fprintf('REGEN_DONE\n');
end
