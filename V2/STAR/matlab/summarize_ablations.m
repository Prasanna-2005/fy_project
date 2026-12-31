function S = summarize_ablations()
% SUMMARIZE_ABLATIONS  STAR component ablations (A3, A4, A5, A7) compared with full STAR.
%   Ablations use the Attack dataset: 3 strategies x strengths {0.55, 0.70} x 30 seeds
%   = 180 paired runs per scenario per variant.
%
%   Statistics: the six cases with the same seed share the same tasks, so the 180
%   rows are not independent. Differences are first averaged within each seed; the
%   Wilcoxon signed-rank test, the 95% t interval and Cohen's dz then use the 30 seed
%   means. pHolm corrects for all 8 tests (4 variants x 2 scenarios).
%   pRow is the Wilcoxon test on the 180 rows, shown only for comparison.
%
%   Writes STAR/results/ablations/star_ablation_summary_wilcoxon.csv. The older
%   star_ablation_summary.csv (sign test on 180 rows) is left as it is.
%   Feasible completion uses V2/shared/metrics/classify_failures.m.

T_CRIT_DF29 = 2.045230;   % two-sided 95%, 30 seeds
starDir = fileparts(mfilename('fullpath'));
rootDir = fileparts(fileparts(starDir));
ablDir  = fullfile(rootDir, 'STAR', 'results', 'ablations');

TrA = readtable(fullfile(rootDir, 'STAR', 'results', 'attack', 'star_realloc_attack_runs.csv'), 'TextType', 'string');
Tab = readtable(fullfile(ablDir, 'star_ablation_runs.csv'), 'TextType', 'string');
TrA = TrA(abs(TrA.strength - 0.55) < 1e-9 | abs(TrA.strength - 0.70) < 1e-9, :);

variants = {'A3_no_chains', 'A4_no_displace', 'A5_no_refine', 'A7_affected_only_screen'};
keys = {'seed', 'strategy_code', 'strength'};
rows = {};
for sc = ["small", "large"]
    ref = sortrows(TrA(TrA.scenario == sc, :), keys);
    for vi = 1:numel(variants)
        v = sortrows(Tab(Tab.variant == variants{vi} & Tab.scenario == sc, :), keys);
        assert(height(v) == 180 && isequal(v(:, keys), ref(:, keys)), 'Pairing mismatch %s/%s', variants{vi}, sc);
        d  = 100 * (v.completionRate - ref.completionRate);
        ds = splitapply(@mean, d, findgroups(v.seed));
        n  = numel(ds);
        half = T_CRIT_DF29 * std(ds) / sqrt(n);
        rows(end + 1, :) = {sc, string(variants{vi}), 100 * mean(v.completionRate), 100 * mean(ref.completionRate), ...
            mean(ds), mean(ds) - half, mean(ds) + half, mean(ds) / std(ds), ...
            sum(ds > 1e-9), sum(abs(ds) <= 1e-9), sum(ds < -1e-9), wilcoxonSignedRank(ds), NaN, wilcoxonSignedRank(d), ...
            100 * mean(v.completionRateFeasible - ref.completionRateFeasible), mean(v.CRI - ref.CRI), ...
            median(v.solver_ms_median)}; %#ok<AGROW>
    end
end
S = cell2table(rows, 'VariableNames', {'scenario', 'variant', 'completionPct', 'starCompletionPct', ...
    'dCompletion_pp', 'ciLow_pp', 'ciHigh_pp', 'cohenDz', 'seedsBetter', 'seedsTied', 'seedsWorse', ...
    'pSeed', 'pHolm', 'pRow', 'dCompletionFeasible_pp', 'dCompletionTimeliness', 'solverMsMedian'});

[p, ord] = sort(S.pSeed);
S.pHolm(ord) = min(1, cummax(p .* (numel(p):-1:1)'));

fprintf('\n  STAR ablations: variant minus full STAR (negative = the component helps)\n');
fprintf('  %-6s %-24s | %8s | %-16s | %6s | %9s | %9s | %9s\n', ...
    'Scen', 'Variant', 'dComp pp', '95% CI', 'dz', 'p (seed)', 'p (Holm)', 'p (rows)');
for r = 1:height(S)
    fprintf('  %-6s %-24s | %+8.2f | [%+6.2f, %+6.2f] | %+6.2f | %9.2e | %9.2e | %9.2e\n', S.scenario(r), S.variant(r), ...
        S.dCompletion_pp(r), S.ciLow_pp(r), S.ciHigh_pp(r), S.cohenDz(r), S.pSeed(r), S.pHolm(r), S.pRow(r));
end
outFile = fullfile(ablDir, 'star_ablation_summary_wilcoxon.csv');
writetable(S, outFile);
fprintf('  Wrote %s\n', outFile);
end

function p = wilcoxonSignedRank(d)
% Two-sided Wilcoxon signed-rank test: zeros dropped, average ranks for ties,
% tie-corrected normal approximation with continuity correction.
d = d(abs(d) > 1e-9);
n = numel(d);
if n == 0, p = 1; return; end
a = round(abs(d), 9);
[u, ~, g] = unique(a);
cnt = accumarray(g, 1, [numel(u), 1]);
lastRank = cumsum(cnt);
rk = lastRank(g) - (cnt(g) - 1) / 2;
wPlus = sum(rk(d > 0));
varW = (n * (n + 1) * (2 * n + 1) - 0.5 * sum(cnt .^ 3 - cnt)) / 24;
z = max(0, abs(wPlus - n * (n + 1) / 4) - 0.5) / sqrt(varW);
p = erfc(z / sqrt(2));
end
