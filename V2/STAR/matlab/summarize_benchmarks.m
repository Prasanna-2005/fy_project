function summarize_benchmarks()
% SUMMARIZE_BENCHMARKS  Verify all 6 benchmark CSVs and compute summary tables & paired statistics.
%   Reads only from V2/BDTR/results/, V2/STAR/results/, and V2/shared/config/.

starDir = fileparts(mfilename('fullpath'));
rootDir = fileparts(fileparts(starDir));
addpath(fullfile(rootDir, 'shared', 'config'));
cfgExp = experiment_config();

bdtrAtkPath   = fullfile(rootDir, 'BDTR', 'results', 'attack', 'bdtr_attack_runs.csv');
bdtrMcPath    = fullfile(rootDir, 'BDTR', 'results', 'montecarlo', 'bdtr_mc_runs.csv');
realAtkPath   = fullfile(rootDir, 'STAR', 'results', 'attack', 'star_realloc_attack_runs.csv');
realMcPath    = fullfile(rootDir, 'STAR', 'results', 'montecarlo', 'star_realloc_mc_runs.csv');
fullAtkPath   = fullfile(rootDir, 'STAR', 'results', 'attack', 'star_realloc_attack_runs.csv');
fullMcPath    = fullfile(rootDir, 'STAR', 'results', 'montecarlo', 'star_realloc_mc_runs.csv');

paths = {bdtrAtkPath, bdtrMcPath, realAtkPath, realMcPath, fullAtkPath, fullMcPath};
for i = 1:numel(paths)
    assert(exist(paths{i}, 'file') == 2, 'Missing CSV: %s', paths{i});
end

TbA = readtable(bdtrAtkPath, 'TextType', 'string');
TbM = readtable(bdtrMcPath,  'TextType', 'string');
TrA = readtable(realAtkPath, 'TextType', 'string');
TrM = readtable(realMcPath,  'TextType', 'string');
TfA = readtable(fullAtkPath, 'TextType', 'string');
TfM = readtable(fullMcPath,  'TextType', 'string');

fprintf('\n====================================================================================================\n');
fprintf('  1. ROW-COUNT & INTEGRITY CHECK\n');
fprintf('====================================================================================================\n');

tables = {TbA, TbM, TrA, TrM, TfA, TfM};
names  = {'BDTR-Attack', 'BDTR-MC', 'STAR-Realloc-Attack', 'STAR-Realloc-MC', 'STAR-Full-Attack', 'STAR-Full-MC'};
expRows = [540, 600, 540, 600, 540, 600];

for i = 1:numel(tables)
    T = tables{i};
    assert(height(T) == expRows(i), 'Row count mismatch for %s: %d vs %d', names{i}, height(T), expRows(i));
    numCols = varfun(@isnumeric, T, 'OutputFormat', 'uniform');
    numMat  = table2array(T(:, numCols));
    nanCnt  = sum(isnan(numMat(:)));
    consErr = max(abs(T.completionRate + T.failedRate + T.unfinishedRate - 1));
    assert(nanCnt == 0, 'Found %d NaNs in %s', nanCnt, names{i});
    assert(consErr < 1e-9, 'Outcome conservation failed in %s: %.3e', names{i}, consErr);
    fprintf('  %-20s | rows = %3d | cols = %2d | NaNs = %d | max outcome conservation err = %.2e\n', ...
        names{i}, height(T), width(T), nanCnt, consErr);
end

% Verify pairing
assert(isequal(TbA.seed, TrA.seed) && isequal(TbA.seed, TfA.seed), 'Attack seed alignment mismatch');
assert(isequal(TbM.seed, TrM.seed) && isequal(TbM.seed, TfM.seed), 'MC seed alignment mismatch');
fprintf('  Pairing check: PASSED (Attack 540 & MC 600 identically ordered across all 3 methods)\n');

% Verify BDTR baseline means
for scCell = {'small', 'large'}
    sc = scCell{1};
    m = strcmpi(TbM.scenario, sc);
    fprintf('  BDTR MC %-5s baseline check: comp = %.4f (%.6f), R_task = %.4f (%.6f), R_time = %.4f, CRI = %.4f\n', ...
        sc, mean(TbM.completionRate(m)), mean(TbM.completionRate(m)), ...
        mean(TbM.R_task(m)), mean(TbM.R_task(m)), ...
        mean(TbM.R_time(m)), mean(TbM.CRI(m)));
end

fprintf('\n====================================================================================================\n');
fprintf('  2. ATTACK EXPERIMENT TABLE (30 paired seeds per cell)\n');
fprintf('====================================================================================================\n');

scenarios = cfgExp.scenarios.names;
stratCodes = {cfgExp.strategies.code};
stratLabels = {cfgExp.strategies.label};
strengths = cfgExp.attack.strengths;

atkTables = {TbA, TrA, TfA};
algoNames = {'BDTR', 'STAR-Realloc', 'STAR-Full'};

for si = 1:numel(scenarios)
    sc = scenarios{si};
    fprintf('\n  --- Scenario: %s ---\n', upper(sc));
    fprintf('  %-8s | %-4s | %-23s | %-23s | %-23s | %-18s\n', ...
        'Strategy', 'Str', 'BDTR (Comp%, CRI, Rt, Rtm)', 'Realloc (Comp%, CRI, Rt, Rtm)', ...
        'Full (Comp%, CRI, Rt, Rtm)', 'dComp% / dCRI (F-B)');
    fprintf('  %s\n', repmat('-', 1, 114));

    for ri = 1:numel(stratCodes)
        criSeq = zeros(3, numel(strengths));
        for ci = 1:numel(strengths)
            mask = strcmpi(TbA.scenario, sc) & strcmpi(TbA.strategy_code, stratCodes{ri}) & ...
                   abs(TbA.strength - strengths(ci)) < 1e-9;
            assert(sum(mask) == 30, 'Expected 30 rows per cell.');

            vals = zeros(3, 4); % [comp%, CRI, R_task, R_time]
            for ai = 1:3
                Ta = atkTables{ai};
                vals(ai, 1) = mean(Ta.completionRate(mask)) * 100;
                vals(ai, 2) = mean(Ta.CRI(mask));
                vals(ai, 3) = mean(Ta.R_task(mask));
                vals(ai, 4) = mean(Ta.R_time(mask));
                criSeq(ai, ci) = vals(ai, 2);
            end
            dCompR = vals(2,1) - vals(1,1);
            dCriR  = vals(2,2) - vals(1,2);
            dCompF = vals(3,1) - vals(1,1);
            dCriF  = vals(3,2) - vals(1,2);

            fprintf('  %-8s | %.2f | %5.2f%% %.4f %.3f %.3f | %5.2f%% %.4f %.3f %.3f | %5.2f%% %.4f %.3f %.3f | R:%+5.2f%%/%+.4f F:%+5.2f%%/%+.4f\n', ...
                stratLabels{ri}, strengths(ci), ...
                vals(1,1), vals(1,2), vals(1,3), vals(1,4), ...
                vals(2,1), vals(2,2), vals(2,3), vals(2,4), ...
                vals(3,1), vals(3,2), vals(3,3), vals(3,4), ...
                dCompR, dCriR, dCompF, dCriF);
        end
        for ai = 1:3
            isMon = all(diff(criSeq(ai, :)) < 0);
            if ~isMon
                fprintf('    [NOTE] %s / %s / %s CRI sequence not strictly decreasing: [%.4f, %.4f, %.4f]\n', ...
                    upper(sc), stratLabels{ri}, algoNames{ai}, criSeq(ai,1), criSeq(ai,2), criSeq(ai,3));
            end
        end
    end

    % Print overall monotonicity summary for this scenario
    fprintf('  Monotonicity (CRI vs strength [0.40, 0.55, 0.70]): ');
    allMon = true;
    for ri = 1:numel(stratCodes)
        for ai = 1:3
            seq = zeros(1, numel(strengths));
            for ci = 1:numel(strengths)
                mask = strcmpi(atkTables{ai}.scenario, sc) & strcmpi(atkTables{ai}.strategy_code, stratCodes{ri}) & ...
                       abs(atkTables{ai}.strength - strengths(ci)) < 1e-9;
                seq(ci) = mean(atkTables{ai}.CRI(mask));
            end
            if ~all(diff(seq) < 0)
                allMon = false;
            end
        end
    end
    if allMon
        fprintf('ALL 9 (strategy x method) sequences strictly decreasing.\n');
    else
        fprintf('See [NOTE] lines above.\n');
    end
end

fprintf('\n====================================================================================================\n');
fprintf('  3. MONTE CARLO TABLE (300 paired seeds per scenario, Random @ 0.55)\n');
fprintf('====================================================================================================\n');

mcTables = {TbM, TrM, TfM};
mcMetrics = {'completionRate', 'CRI', 'R_task', 'R_time', 'meanPostCompTime', 'R_time_legacy', 'CRI_legacy'};

for si = 1:numel(scenarios)
    sc = scenarios{si};
    fprintf('\n  --- Scenario: %s (n = 300) ---\n', upper(sc));
    fprintf('  %-18s | %-21s | %-21s | %-21s\n', 'Metric', 'BDTR (mean +- SD)', 'STAR-Realloc (mean +- SD)', 'STAR-Full (mean +- SD)');
    fprintf('  %s\n', repmat('-', 1, 90));

    masks = cell(1, 3);
    for ai = 1:3
        masks{ai} = strcmpi(mcTables{ai}.scenario, sc);
        assert(sum(masks{ai}) == 300, 'Expected 300 MC rows.');
    end

    for mi = 1:numel(mcMetrics)
        mn = mcMetrics{mi};
        vals = zeros(3, 2);
        for ai = 1:3
            v = mcTables{ai}.(mn)(masks{ai});
            vals(ai, 1) = mean(v);
            vals(ai, 2) = std(v);
        end
        if strcmp(mn, 'meanPostCompTime')
            fprintf('  %-18s | %8.2f +- %7.2f   | %8.2f +- %7.2f   | %8.2f +- %7.2f\n', ...
                mn, vals(1,1), vals(1,2), vals(2,1), vals(2,2), vals(3,1), vals(3,2));
        else
            fprintf('  %-18s | %8.4f +- %7.4f   | %8.4f +- %7.4f   | %8.4f +- %7.4f\n', ...
                mn, vals(1,1), vals(1,2), vals(2,1), vals(2,2), vals(3,1), vals(3,2));
        end
    end

    % STAR-only diagnostics & solver runtime
    for mnCell = {'screened_count', 'displaced_count'}
        mn = mnCell{1};
        vR = TrM.(mn)(masks{2});
        vF = TfM.(mn)(masks{3});
        fprintf('  %-18s | %19s   | %8.2f +- %7.2f   | %8.2f +- %7.2f\n', ...
            mn, 'N/A', mean(vR), std(vR), mean(vF), std(vF));
    end
    fprintf('  %-18s | %19s   | med=%6.2f  p95=%6.2f | med=%6.2f  p95=%6.2f\n', ...
        'solver_ms_median', 'N/A', ...
        median(TrM.solver_ms_median(masks{2})), calcPrctile(TrM.solver_ms_median(masks{2}), 95), ...
        median(TfM.solver_ms_median(masks{3})), calcPrctile(TfM.solver_ms_median(masks{3}), 95));
    fprintf('  %-18s | %19s   | med=%6.2f  p95=%6.2f | med=%6.2f  p95=%6.2f\n', ...
        'solver_ms_p95', 'N/A', ...
        median(TrM.solver_ms_p95(masks{2})), calcPrctile(TrM.solver_ms_p95(masks{2}), 95), ...
        median(TfM.solver_ms_p95(masks{3})), calcPrctile(TfM.solver_ms_p95(masks{3}), 95));
end

fprintf('\n  --- Paired Statistical Tests vs. BDTR (300 seeds; 2,000-resample Bootstrap 95%% CI, Holm-adjusted Wilcoxon) ---\n');
rng(20261129, 'twister');
primMetrics = {'completionRate', 'CRI', 'R_task', 'R_time'};
compPairs = {{'STAR-Realloc', TrM}, {'STAR-Full', TfM}};

% Collect all 16 tests to apply Holm-Bonferroni adjustment cleanly
nTests = numel(scenarios) * numel(compPairs) * numel(primMetrics);
rec = struct('sc', {}, 'algo', {}, 'metric', {}, 'meanDiff', {}, 'ciLo', {}, 'ciHi', {}, ...
    'pRaw', {}, 'pHolm', {}, 'wins', {}, 'ties', {}, 'losses', {});
idx = 0;

for si = 1:numel(scenarios)
    sc = scenarios{si};
    mB = strcmpi(TbM.scenario, sc);
    for ci = 1:numel(compPairs)
        algoLabel = compPairs{ci}{1};
        Tc = compPairs{ci}{2};
        mC = strcmpi(Tc.scenario, sc);
        for mi = 1:numel(primMetrics)
            mn = primMetrics{mi};
            d = Tc.(mn)(mC) - TbM.(mn)(mB);
            idx = idx + 1;
            rec(idx).sc = upper(sc);
            rec(idx).algo = algoLabel;
            rec(idx).metric = mn;
            rec(idx).meanDiff = mean(d);

            % 2,000-resample bootstrap 95% CI
            nBoot = 2000;
            bootMeans = zeros(nBoot, 1);
            nD = numel(d);
            for b = 1:nBoot
                samp = d(randi(nD, nD, 1));
                bootMeans(b) = mean(samp);
            end
            rec(idx).ciLo = calcPrctile(bootMeans, 2.5);
            rec(idx).ciHi = calcPrctile(bootMeans, 97.5);

            rec(idx).pRaw = wilcoxonSignedRank(d);
            rec(idx).wins   = sum(d > 1e-12);
            rec(idx).ties   = sum(abs(d) <= 1e-12);
            rec(idx).losses = sum(d < -1e-12);
        end
    end
end

% Holm-Bonferroni correction across the 16 primary comparisons
[~, ord] = sort([rec.pRaw]);
adj = zeros(1, nTests);
runningMax = 0;
for k = 1:nTests
    val = (nTests - k + 1) * rec(ord(k)).pRaw;
    if val > runningMax
        runningMax = val;
    end
    adj(ord(k)) = min(1.0, runningMax);
end
for k = 1:nTests
    rec(k).pHolm = adj(k);
end

fprintf('  %-5s | %-12s | %-14s | %-9s | %-21s | %-10s | %-10s | %-13s\n', ...
    'Scen', 'Comparison', 'Metric', 'Mean Diff', '95% Bootstrap CI', 'p (raw)', 'p (Holm)', 'W / T / L');
fprintf('  %s\n', repmat('-', 1, 110));
for k = 1:nTests
    r = rec(k);
    fprintf('  %-5s | %-12s | %-14s | %+9.4f | [%+8.4f, %+8.4f] | %.3e | %.3e | %3d / %2d / %3d\n', ...
        r.sc, r.algo, r.metric, r.meanDiff, r.ciLo, r.ciHi, r.pRaw, r.pHolm, r.wins, r.ties, r.losses);
end
fprintf('\n');
end

function p = wilcoxonSignedRank(d)
% Two-sided Wilcoxon signed-rank test (with tie correction, normal approximation).
d = d(:);
d = d(abs(d) > 1e-12);
n = numel(d);
if n == 0
    p = 1.0;
    return;
end
absD = abs(d);
[sortedAbs, ord] = sort(absD);
ranks = zeros(n, 1);
tieTerm = 0;
i = 1;
while i <= n
    j = i;
    while j < n && abs(sortedAbs(j + 1) - sortedAbs(i)) <= 1e-12
        j = j + 1;
    end
    avgRank = 0.5 * (i + j);
    ranks(i:j) = avgRank;
    tLen = j - i + 1;
    if tLen > 1
        tieTerm = tieTerm + tLen * (tLen^2 - 1);
    end
    i = j + 1;
end
origRanks = zeros(n, 1);
origRanks(ord) = ranks;

Wplus = sum(origRanks(d > 0));
muW = n * (n + 1) / 4;
varW = (n * (n + 1) * (2 * n + 1) - 0.5 * tieTerm) / 24;
if varW <= 0
    p = 1.0;
    return;
end
% Continuity-corrected z-statistic
z = (abs(Wplus - muW) - 0.5) / sqrt(varW);
z = max(0, z);
p = erfc(z / sqrt(2));
end

function val = calcPrctile(x, pct)
xs = sort(x(:));
n = numel(xs);
if n == 0
    val = NaN;
elseif n == 1
    val = xs(1);
else
    pos = (pct / 100) * n + 0.5;
    if pos <= 1
        val = xs(1);
    elseif pos >= n
        val = xs(n);
    else
        lo = floor(pos);
        hi = ceil(pos);
        val = xs(lo) + (pos - lo) * (xs(hi) - xs(lo));
    end
end
end
