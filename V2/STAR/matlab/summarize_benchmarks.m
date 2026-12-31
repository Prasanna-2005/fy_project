function summarize_benchmarks()
% SUMMARIZE_BENCHMARKS  Verify all 4 benchmark CSVs and compute BDTR vs STAR summary tables & paired statistics.
%   STAR = BDTR initial allocation + STAR recovery (star-realloc).
%   Reads only from V2/BDTR/results/, V2/STAR/results/, and V2/shared/config/.
%   nImpossible uses the shared data-only definition in V2/shared/metrics/classify_failures.m.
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
addpath(fullfile(rootDir, 'shared', 'config'), fullfile(rootDir, 'shared', 'metrics'));
[~, metricNames] = add_metric_aliases();  % clearer display names for our own scores
shown = containers.Map([{metricNames.old}, {'R_time_legacy', 'CRI_legacy'}], ...
    [{metricNames.new}, {'queueRecoveryScore', 'queueCompositeScore'}]);
cfgExp = experiment_config();

bdtrAtkPath   = fullfile(rootDir, 'BDTR', 'results', 'attack', 'bdtr_attack_runs.csv');
bdtrMcPath    = fullfile(rootDir, 'BDTR', 'results', 'montecarlo', 'bdtr_mc_runs.csv');
realAtkPath   = fullfile(rootDir, 'STAR', 'results', 'attack', 'star_realloc_attack_runs.csv');
realMcPath    = fullfile(rootDir, 'STAR', 'results', 'montecarlo', 'star_realloc_mc_runs.csv');

paths = {bdtrAtkPath, bdtrMcPath, realAtkPath, realMcPath};
for i = 1:numel(paths)
    assert(exist(paths{i}, 'file') == 2, 'Missing CSV: %s', paths{i});
end

TbA = readtable(bdtrAtkPath, 'TextType', 'string');
TbM = readtable(bdtrMcPath,  'TextType', 'string');
TrA = readtable(realAtkPath, 'TextType', 'string');
TrM = readtable(realMcPath,  'TextType', 'string');

fprintf('\n====================================================================================================\n');
fprintf('  1. ROW-COUNT & INTEGRITY CHECK\n');
fprintf('====================================================================================================\n');

tables = {TbA, TbM, TrA, TrM};
names  = {'BDTR-Attack', 'BDTR-MC', 'STAR-Attack', 'STAR-MC'};
expRows = [540, 600, 540, 600];

for i = 1:numel(tables)
    T = tables{i};
    assert(height(T) == expRows(i), 'Row count mismatch for %s: %d vs %d', names{i}, height(T), expRows(i));
    numCols = varfun(@isnumeric, T, 'OutputFormat', 'uniform');
    numMat  = table2array(T(:, numCols));
    nanCnt  = sum(isnan(numMat(:)));
    consErr = max(abs(T.completionRate + T.failedRate + T.unfinishedRate - 1));
    assert(nanCnt == 0, 'Found %d NaNs in %s', nanCnt, names{i});
    assert(consErr < 1e-9, 'Outcome conservation failed in %s: %.3e', names{i}, consErr);

    total = T.nCompleted + T.nImpossible + T.nDeadlineMiss + T.nUnfinished;
    feasible = T.nCompleted + T.nDeadlineMiss + T.nUnfinished;
    assert(all(total > 0) && max(abs(T.completionRate - T.nCompleted ./ total)) < 1e-9, ...
        'Failure-cause counts are inconsistent in %s', names{i});
    assert(all(feasible > 0) && max(abs(T.completionRateFeasible - T.nCompleted ./ feasible)) < 1e-9, ...
        'Completion over feasible tasks is inconsistent in %s', names{i});
    fprintf('  %-20s | rows = %3d | cols = %2d | NaNs = %d | max outcome conservation err = %.2e\n', ...
        names{i}, height(T), width(T), nanCnt, consErr);
end

% Verify pairing
pairCols = {'scenario', 'strategy_code', 'strength', 'seed', 'instance_seed', 'attack_seed', 'realised_slots'};
for c = 1:numel(pairCols)
    pc = pairCols{c};
    assert(isequal(TbA.(pc), TrA.(pc)), 'Attack pairing mismatch in %s', pc);
    assert(isequal(TbM.(pc), TrM.(pc)), 'MC pairing mismatch in %s', pc);
end
fprintf('  Pairing check: PASSED (Attack 540 & MC 600 identically ordered for BDTR and STAR)\n');

% Verify BDTR baseline means
for scCell = {'small', 'large'}
    sc = scCell{1};
    m = strcmpi(TbM.scenario, sc);
    fprintf('  BDTR MC %-5s baseline check: comp = %.4f, feasible comp = %.4f, impossible/run = %.2f, deadline misses/run = %.2f, completion-timeliness = %.4f\n', ...
        sc, mean(TbM.completionRate(m)), mean(TbM.completionRateFeasible(m)), ...
        mean(TbM.nImpossible(m)), mean(TbM.nDeadlineMiss(m)), mean(TbM.CRI(m)));
end

fprintf('\n====================================================================================================\n');
fprintf('  2. ATTACK EXPERIMENT TABLE (30 paired seeds per cell)\n');
fprintf('====================================================================================================\n');
fprintf('  Feas%% = completion over feasible tasks. Impossible and deadline misses are totals over 30 runs.\n');
fprintf('  W/T/L = paired runs where STAR completion is higher / equal / lower than BDTR.\n');

scenarios = cfgExp.scenarios.names;
stratCodes = {cfgExp.strategies.code};
stratLabels = {cfgExp.strategies.label};
strengths = cfgExp.attack.strengths;

atkTables = {TbA, TrA};
algoNames = {'BDTR', 'STAR'};

for si = 1:numel(scenarios)
    sc = scenarios{si};
    fprintf('\n  --- Scenario: %s ---\n', upper(sc));
    fprintf('  %-8s | %-4s | %-17s | %-9s | %-17s | %-10s | %-11s | %-11s | %-15s\n', ...
        'Strategy', 'Str', 'Comp% (BDTR/STAR)', 'dComp pp', 'Feas% (BDTR/STAR)', 'W/T/L', ...
        'Imposs B/S', 'Missed B/S', 'Timeliness B/S');
    sep = repmat('-', 1, 126);
    fprintf('  %s\n', sep);

    criSeq = zeros(2, numel(strengths), numel(stratCodes));
    for ri = 1:numel(stratCodes)
        for ci = 1:numel(strengths)
            mask = strcmpi(TbA.scenario, sc) & strcmpi(TbA.strategy_code, stratCodes{ri}) & ...
                   abs(TbA.strength - strengths(ci)) < 1e-9;
            assert(sum(mask) == 30, 'Expected 30 rows per cell.');
            printGroup(stratLabels{ri}, sprintf('%.2f', strengths(ci)), TbA(mask, :), TrA(mask, :));
            for ai = 1:2
                criSeq(ai, ci, ri) = mean(atkTables{ai}.CRI(mask));
            end
        end
        for ai = 1:2
            if ~all(diff(criSeq(ai, :, ri)) < 0)
                fprintf('    [NOTE] %s / %s / %s completion-timeliness sequence not strictly decreasing: [%.4f, %.4f, %.4f]\n', ...
                    upper(sc), stratLabels{ri}, algoNames{ai}, criSeq(ai,1,ri), criSeq(ai,2,ri), criSeq(ai,3,ri));
            end
        end
    end
    fprintf('  %s\n', sep);
    m = strcmpi(TbA.scenario, sc);
    printGroup('All', '', TbA(m, :), TrA(m, :));

    fprintf('  Monotonicity (completion-timeliness vs strength [0.40, 0.55, 0.70]): ');
    allMon = true;
    for ri = 1:numel(stratCodes)
        for ai = 1:2
            if ~all(diff(criSeq(ai, :, ri)) < 0)
                allMon = false;
            end
        end
    end
    if allMon
        fprintf('ALL 6 (strategy x method) sequences strictly decreasing.\n');
    else
        fprintf('See [NOTE] lines above.\n');
    end
end

fprintf('\n====================================================================================================\n');
fprintf('  3. MONTE CARLO TABLE (300 paired seeds per scenario, Random @ 0.55)\n');
fprintf('====================================================================================================\n');

mcTables = {TbM, TrM};
mcMetrics = {'completionRate', 'completionRateFeasible', 'nImpossible', 'nDeadlineMiss', 'nUnfinished', ...
    'CRI', 'meanPostCompTime', 'R_task', 'R_time', 'R_time_legacy', 'CRI_legacy'};
secondaryMetrics = {'R_task', 'R_time', 'R_time_legacy', 'CRI_legacy'};

for si = 1:numel(scenarios)
    sc = scenarios{si};
    fprintf('\n  --- Scenario: %s (n = 300) ---\n', upper(sc));
    fprintf('  %-22s | %-21s | %-21s\n', 'Metric', 'BDTR (mean +- SD)', 'STAR (mean +- SD)');
    fprintf('  %s\n', repmat('-', 1, 74));

    masks = cell(1, 2);
    for ai = 1:2
        masks{ai} = strcmpi(mcTables{ai}.scenario, sc);
        assert(sum(masks{ai}) == 300, 'Expected 300 MC rows.');
    end

    for mi = 1:numel(mcMetrics)
        mn = mcMetrics{mi};
        if strcmp(mn, secondaryMetrics{1})
            fprintf('  -- Secondary metrics --\n');
        end
        vals = zeros(2, 2);
        for ai = 1:2
            v = mcTables{ai}.(mn)(masks{ai});
            vals(ai, 1) = mean(v);
            vals(ai, 2) = std(v);
        end
        if strcmp(mn, 'meanPostCompTime') || startsWith(mn, 'n')
            fprintf('  %-22s | %8.2f +- %7.2f   | %8.2f +- %7.2f\n', ...
                displayName(shown, mn), vals(1,1), vals(1,2), vals(2,1), vals(2,2));
        else
            fprintf('  %-25s | %8.4f +- %7.4f   | %8.4f +- %7.4f\n', ...
                displayName(shown, mn), vals(1,1), vals(1,2), vals(2,1), vals(2,2));
        end
    end
    fprintf('  %-22s | BDTR: impossible %d, deadline miss %d, unfinished %d\n', ...
        'Total failure causes', sum(TbM.nImpossible(masks{1})), sum(TbM.nDeadlineMiss(masks{1})), sum(TbM.nUnfinished(masks{1})));
    fprintf('  %-22s | STAR: impossible %d, deadline miss %d, unfinished %d\n', '', ...
        sum(TrM.nImpossible(masks{2})), sum(TrM.nDeadlineMiss(masks{2})), sum(TrM.nUnfinished(masks{2})));

    % STAR-only diagnostics & solver runtime
    for mnCell = {'screened_count', 'displaced_count'}
        mn = mnCell{1};
        vR = TrM.(mn)(masks{2});
        fprintf('  %-22s | %19s   | %8.2f +- %7.2f\n', mn, 'N/A', mean(vR), std(vR));
    end
    for mnCell = {'solver_ms_median', 'solver_ms_p95'}
        mn = mnCell{1};
        vR = TrM.(mn)(masks{2});
        fprintf('  %-22s | %19s   | med=%6.2f  p95=%6.2f\n', mn, 'N/A', median(vR), calcPrctile(vR, 95));
    end
end

fprintf('\n====================================================================================================\n');
fprintf('  4. STAR SOLVER TIME BY EXPERIMENT (ms)\n');
fprintf('====================================================================================================\n');
fprintf('  %-8s | %-5s | %-20s | %-17s\n', 'Experiment', 'Scen', 'Median of run medians', 'Median of run p95');
fprintf('  %s\n', repmat('-', 1, 62));
expTables = {TrA, TrM};
expNames = {'Attack', 'MC'};
for ei = 1:2
    for si = 1:numel(scenarios)
        sc = scenarios{si};
        T = expTables{ei};
        m = strcmpi(T.scenario, sc);
        fprintf('  %-8s | %-5s | %20.2f | %17.2f\n', expNames{ei}, upper(sc), ...
            median(T.solver_ms_median(m)), median(T.solver_ms_p95(m)));
    end
end

fprintf('\n  --- Paired Statistical Tests vs. BDTR (300 seeds; 2,000-resample Bootstrap 95%% CI, Holm-adjusted Wilcoxon) ---\n');
fprintf('  Differences are STAR - BDTR. Wins mean STAR is better (lower values for nImpossible and nDeadlineMiss).\n');
rng(20261129, 'twister');
primMetrics = {'completionRate', 'completionRateFeasible', 'nImpossible', 'nDeadlineMiss', ...
    'CRI', 'R_task', 'R_time'};
lowerBetter = {'nImpossible', 'nDeadlineMiss'};
compPairs = {{'STAR', TrM}};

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
            better = d;
            if any(strcmp(mn, lowerBetter))
                better = -d;
            end
            rec(idx).wins   = sum(better > 1e-12);
            rec(idx).ties   = sum(abs(d) <= 1e-12);
            rec(idx).losses = sum(better < -1e-12);
        end
    end
end

% Holm-Bonferroni correction across all paired comparisons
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

fprintf('  %-5s | %-12s | %-22s | %-9s | %-21s | %-10s | %-10s | %-13s\n', ...
    'Scen', 'Comparison', 'Metric', 'Mean Diff', '95% Bootstrap CI', 'p (raw)', 'p (Holm)', 'W / T / L');
fprintf('  %s\n', repmat('-', 1, 118));
for k = 1:nTests
    r = rec(k);
    fprintf('  %-5s | %-12s | %-22s | %+9.4f | [%+8.4f, %+8.4f] | %.3e | %.3e | %3d / %2d / %3d\n', ...
        r.sc, r.algo, displayName(shown, r.metric), r.meanDiff, r.ciLo, r.ciHi, r.pRaw, r.pHolm, r.wins, r.ties, r.losses);
end
fprintf('\n');
end

function s = displayName(shown, column)
s = column;
if isKey(shown, column), s = shown(column); end
end

function printGroup(label, strength, B, S)
d = S.completionRate - B.completionRate;
wlt = sprintf('%d/%d/%d', sum(d > 1e-12), sum(abs(d) <= 1e-12), sum(d < -1e-12));
comp = sprintf('%6.2f / %6.2f', 100 * mean(B.completionRate), 100 * mean(S.completionRate));
feas = sprintf('%6.2f / %6.2f', 100 * mean(B.completionRateFeasible), 100 * mean(S.completionRateFeasible));
imp = sprintf('%d/%d', sum(B.nImpossible), sum(S.nImpossible));
mis = sprintf('%d/%d', sum(B.nDeadlineMiss), sum(S.nDeadlineMiss));
cri = sprintf('%.4f / %.4f', mean(B.CRI), mean(S.CRI));
fprintf('  %-8s | %-4s | %-17s | %+9.2f | %-17s | %-10s | %-11s | %-11s | %-15s\n', ...
    label, strength, comp, 100 * mean(d), feas, wlt, imp, mis, cri);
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
