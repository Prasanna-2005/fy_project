function summarize_ablations()
% SUMMARIZE_ABLATIONS  v2-fixes: STAR component ablations (A3, A4, A5, A7) vs STAR.
%   STAR = BDTR initial allocation + STAR recovery (star-realloc). This summary compares
%   BDTR, STAR, and the ablation variants.
%   Ablations use the Attack dataset, 3 strategies x strengths {0.55, 0.70}
%   x 30 seeds = 180 paired runs per scenario per variant.
%   Writes STAR/results/ablations/star_ablation_summary.csv and prints tables.
%   Feasible completion uses the shared data-only definition in V2/shared/metrics/classify_failures.m.
%
%   "Impossible" is an optimistic (generous) bound: it asks whether any drone carrying the
%   required payload could finish the task if it had nothing else to do, flying straight from
%   its t=0 position and ignoring queues and other tasks. Only clearly hopeless tasks are
%   excluded, so the feasible denominator is as large as possible. Feasible completion
%   therefore means completion over tasks that were not provably impossible, not completion
%   over truly achievable tasks. This definition is identical for both algorithms, and raw
%   completion remains the headline metric.

starDir = fileparts(mfilename('fullpath'));
rootDir = fileparts(fileparts(starDir));

TbA = readtable(fullfile(rootDir, 'BDTR', 'results', 'attack', 'bdtr_attack_runs.csv'), 'TextType', 'string');
TrA = readtable(fullfile(rootDir, 'STAR', 'results', 'attack', 'star_realloc_attack_runs.csv'), 'TextType', 'string');
ablPath = fullfile(rootDir, 'STAR', 'results', 'ablations', 'star_ablation_runs.csv');
Tab = readtable(ablPath, 'TextType', 'string');

variants = {'A3_no_chains', 'A4_no_displace', 'A5_no_refine', 'A7_affected_only_screen'};
inSub = @(T) abs(T.strength - 0.55) < 1e-9 | abs(T.strength - 0.70) < 1e-9;
key = @(T) strcat(T.scenario, '|', T.strategy_code, '|', string(T.strength), '|', string(T.seed));

fprintf('\n  Ablation rows: %d | variants: %s\n', height(Tab), strjoin(unique(Tab.variant)', ', '));

rows = {};
fprintf('\n  %-8s %-24s | %7s | %7s | %8s | %8s | %8s | %-11s | %-11s | %9s | %8s\n', ...
    'Scenario', 'Variant', 'Comp%', 'STAR%', 'dComp pp', 'dFeas pp', 'dCRI', 'W/L/T comp', 'W/L/T CRI', 'sign p', 'solv ms');
for sc = ["small", "large"]
    mR = strcmpi(TrA.scenario, sc) & inSub(TrA);
    Tref = sortrows(TrA(mR, :), {'strategy_code', 'strength', 'seed'});
    mB = strcmpi(TbA.scenario, sc) & inSub(TbA);
    Tbd = sortrows(TbA(mB, :), {'strategy_code', 'strength', 'seed'});
    fprintf('  [%s] BDTR comp %.2f%% | STAR comp %.2f%% (feasible %.2f%%) | n=%d\n', upper(sc), ...
        100 * mean(Tbd.completionRate), 100 * mean(Tref.completionRate), 100 * mean(Tref.completionRateFeasible), height(Tref));
    for vi = 1:numel(variants)
        vn = variants{vi};
        mV = strcmpi(Tab.variant, vn) & strcmpi(Tab.scenario, sc);
        Tv = sortrows(Tab(mV, :), {'strategy_code', 'strength', 'seed'});
        assert(height(Tv) == height(Tref), 'Row mismatch %s/%s', vn, sc);
        assert(isequal(key(Tv), key(Tref)), 'Pairing mismatch %s/%s', vn, sc);
        dC = (Tv.completionRate - Tref.completionRate) * 100;
        dF = (Tv.completionRateFeasible - Tref.completionRateFeasible) * 100;
        dR = Tv.CRI - Tref.CRI;
        w = sum(dC > 1e-9); l = sum(dC < -1e-9); t = sum(abs(dC) <= 1e-9);
        wc = sum(dR > 1e-12); lc = sum(dR < -1e-12); tc = numel(dR) - wc - lc;
        p = signTest(w, l);
        fprintf('  %-8s %-24s | %7.2f | %7.2f | %+8.2f | %+8.2f | %+8.4f | %3d/%3d/%3d | %3d/%3d/%3d | %9.2e | %8.1f\n', ...
            sc, vn, 100 * mean(Tv.completionRate), 100 * mean(Tref.completionRate), mean(dC), mean(dF), mean(dR), ...
            w, l, t, wc, lc, tc, p, median(Tv.solver_ms_median));
        rows(end+1, :) = {char(sc), vn, 100 * mean(Tv.completionRate), 100 * mean(Tref.completionRate), mean(dC), mean(dF), mean(dR), ...
            w, l, t, wc, lc, tc, p, median(Tv.solver_ms_median)}; %#ok<AGROW>
    end
end
S = cell2table(rows, 'VariableNames', {'scenario', 'variant', 'completionPct', 'starCompletionPct', 'dCompletion_pp', ...
    'dCompletionFeasible_pp', 'dCRI', 'compWins', 'compLosses', 'compTies', 'criWins', 'criLosses', 'criTies', 'signTestP', 'solverMsMedian'});
writetable(S, fullfile(rootDir, 'STAR', 'results', 'ablations', 'star_ablation_summary.csv'));
fprintf('\nSaved summary CSV.\n');
end

function p = signTest(w, l)
% Two-sided exact sign test on discordant pairs.
n = w + l;
if n == 0
    p = 1;
    return;
end
k = min(w, l);
i = 0:k;
c = sum(exp(gammaln(n + 1) - gammaln(i + 1) - gammaln(n - i + 1) - n * log(2)));
p = min(1, 2 * c);
end
