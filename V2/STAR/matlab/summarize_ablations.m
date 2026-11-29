function summarize_ablations()
% SUMMARIZE_ABLATIONS  Verify & summarize the 2x2 factorial matrix and A1-A7 ablations.
%   Reads CSVs from V2/BDTR/results/ and V2/STAR/results/.

starDir = fileparts(mfilename('fullpath'));
rootDir = fileparts(fileparts(starDir));
addpath(fullfile(rootDir, 'shared', 'config'));

bdtrAtkPath = fullfile(rootDir, 'BDTR', 'results', 'attack', 'bdtr_attack_runs.csv');
bdtrMcPath  = fullfile(rootDir, 'BDTR', 'results', 'montecarlo', 'bdtr_mc_runs.csv');
realAtkPath = fullfile(rootDir, 'STAR', 'results', 'attack', 'star_realloc_attack_runs.csv');
realMcPath  = fullfile(rootDir, 'STAR', 'results', 'montecarlo', 'star_realloc_mc_runs.csv');
initAtkPath = fullfile(rootDir, 'STAR', 'results', 'attack', 'star_init_bdtr_realloc_attack_runs.csv');
initMcPath  = fullfile(rootDir, 'STAR', 'results', 'montecarlo', 'star_init_bdtr_realloc_mc_runs.csv');
fullAtkPath = fullfile(rootDir, 'STAR', 'results', 'attack', 'star_full_attack_runs.csv');
fullMcPath  = fullfile(rootDir, 'STAR', 'results', 'montecarlo', 'star_full_mc_runs.csv');
ablPath     = fullfile(rootDir, 'STAR', 'results', 'ablations', 'star_ablation_runs.csv');

TbA = readtable(bdtrAtkPath, 'TextType', 'string');
TbM = readtable(bdtrMcPath,  'TextType', 'string');
TrA = readtable(realAtkPath, 'TextType', 'string');
TrM = readtable(realMcPath,  'TextType', 'string');
TiA = readtable(initAtkPath, 'TextType', 'string');
TiM = readtable(initMcPath,  'TextType', 'string');
TfA = readtable(fullAtkPath, 'TextType', 'string');
TfM = readtable(fullMcPath,  'TextType', 'string');
Tab = readtable(ablPath,     'TextType', 'string');

fprintf('\n====================================================================================================\n');
fprintf('  1. INTEGRITY CHECK (2x2 Off-Diagonal + 7 Ablations)\n');
fprintf('====================================================================================================\n');

chkTables = {TiA, TiM, Tab};
chkNames  = {'STAR-Init+BDTR-Realloc-Attack', 'STAR-Init+BDTR-Realloc-MC', 'STAR-Ablations'};
expRows   = [540, 600, 2520];
for i = 1:numel(chkTables)
    T = chkTables{i};
    assert(height(T) == expRows(i), 'Row count mismatch for %s: %d vs %d', chkNames{i}, height(T), expRows(i));
    numCols = varfun(@isnumeric, T, 'OutputFormat', 'uniform');
    nanCnt  = sum(isnan(table2array(T(:, numCols))), 'all');
    consErr = max(abs(T.completionRate + T.failedRate + T.unfinishedRate - 1));
    assert(nanCnt == 0, 'NaNs found in %s', chkNames{i});
    assert(consErr < 1e-9, 'Outcome conservation failed in %s', chkNames{i});
    fprintf('  %-30s | rows = %4d | cols = %2d | NaNs = %d | max cons err = %.2e\n', ...
        chkNames{i}, height(T), width(T), nanCnt, consErr);
end
assert(isequal(TbA.seed, TiA.seed) && isequal(TbM.seed, TiM.seed), 'Off-diagonal pairing mismatch.');

fprintf('\n====================================================================================================\n');
fprintf('  2. 2x2 FACTORIAL MATRIX (BDTR-Init vs STAR-Init  x  BDTR-Realloc vs STAR-Realloc)\n');
fprintf('====================================================================================================\n');

for expCell = {{'MONTE CARLO (n=300/scen, Random @ 0.55)', {TbM, TrM, TiM, TfM}}, ...
               {'ATTACK ALL-CELLS (n=270/scen, 3 strats x 3 strengths)', {TbA, TrA, TiA, TfA}}}
    titleStr = expCell{1}{1};
    tList    = expCell{1}{2};
    fprintf('\n  --- %s ---\n', titleStr);
    for scCell = {'small', 'large'}
        sc = scCell{1};
        mB = strcmpi(tList{1}.scenario, sc);
        mR = strcmpi(tList{2}.scenario, sc);
        mI = strcmpi(tList{3}.scenario, sc);
        mF = strcmpi(tList{4}.scenario, sc);

        [cB, criB, rtB, rtmB] = getMeans(tList{1}, mB);
        [cR, criR, rtR, rtmR] = getMeans(tList{2}, mR);
        [cI, criI, rtI, rtmI] = getMeans(tList{3}, mI);
        [cF, criF, rtF, rtmF] = getMeans(tList{4}, mF);

        fprintf('  [%s]\n', upper(sc));
        fprintf('    %-26s | Comp%%   | CRI    | R_task | R_time\n', 'Cell');
        fprintf('    %s\n', repmat('-', 1, 64));
        fprintf('    %-26s | %6.2f%% | %.4f | %.4f | %.4f\n', 'BDTR (BDTR-Init + BDTR)',      cB*100, criB, rtB, rtmB);
        fprintf('    %-26s | %6.2f%% | %.4f | %.4f | %.4f\n', 'STAR-Realloc (BDTR + STAR)',   cR*100, criR, rtR, rtmR);
        fprintf('    %-26s | %6.2f%% | %.4f | %.4f | %.4f\n', 'STAR-Init+BDTR (STAR + BDTR)', cI*100, criI, rtI, rtmI);
        fprintf('    %-26s | %6.2f%% | %.4f | %.4f | %.4f\n', 'STAR-Full (STAR + STAR)',      cF*100, criF, rtF, rtmF);
        fprintf('    Decomposition vs BDTR:\n');
        fprintf('      Init effect    (STAR-Init+BDTR - BDTR): %+6.2f pp Comp | %+.4f CRI | %+.4f R_task | %+.4f R_time\n', ...
            (cI-cB)*100, criI-criB, rtI-rtB, rtmI-rtmB);
        fprintf('      Realloc effect (STAR-Realloc   - BDTR): %+6.2f pp Comp | %+.4f CRI | %+.4f R_task | %+.4f R_time\n', ...
            (cR-cB)*100, criR-criB, rtR-rtB, rtmR-rtmB);
        fprintf('      Full gain      (STAR-Full      - BDTR): %+6.2f pp Comp | %+.4f CRI | %+.4f R_task | %+.4f R_time\n', ...
            (cF-cB)*100, criF-criB, rtF-rtB, rtmF-rtmB);
        fprintf('      Interaction    (Full - Init - Realloc + BDTR): %+6.2f pp Comp | %+.4f CRI\n', ...
            (cF - cI - cR + cB)*100, criF - criI - criR + criB);
    end
end

fprintf('\n====================================================================================================\n');
fprintf('  3. COMPONENT ABLATION SUITE (A1-A7; 3 strategies x {0.55, 0.70} x 30 seeds)\n');
fprintf('====================================================================================================\n');

rng(20261129, 'twister');

% Restrict reference baselines (STAR-Full, STAR-Realloc, BDTR) to strengths {0.55, 0.70}
subMaskF = abs(TfA.strength - 0.55) < 1e-9 | abs(TfA.strength - 0.70) < 1e-9;
subMaskR = abs(TrA.strength - 0.55) < 1e-9 | abs(TrA.strength - 0.70) < 1e-9;
subMaskB = abs(TbA.strength - 0.55) < 1e-9 | abs(TbA.strength - 0.70) < 1e-9;
TfSub = TfA(subMaskF, :);
TrSub = TrA(subMaskR, :);
TbSub = TbA(subMaskB, :);

a1to6 = {'A1_threshold_blind', 'A2_no_opp_cost', 'A3_no_chains', ...
         'A4_no_displace', 'A5_no_refine', 'A6_no_scarcity'};

subsets = { {'OVERALL (180 runs/scen)', ''}, {'DIRECT ATTACK ONLY (60 runs/scen)', 'directed'} };

for subIdx = 1:numel(subsets)
    subTitle = subsets{subIdx}{1};
    stratFilter = subsets{subIdx}{2};
    fprintf('\n  === %s ===\n', subTitle);

    for scCell = {'small', 'large'}
        sc = scCell{1};
        fprintf('\n  --- %s Scenario: A1-A6 paired deltas vs STAR-Full ---\n', upper(sc));
        fprintf('  %-20s | %-18s | %-18s | %-9s | %-9s | %-8s | %-10s\n', ...
            'Variant', 'dComp% [95% CI]', 'dCRI [95% CI]', 'dR_task', 'dR_time', 'solv_med', 'p_Holm(CRI)');
        fprintf('  %s\n', repmat('-', 1, 108));

        if isempty(stratFilter)
            mRef = strcmpi(TfSub.scenario, sc);
        else
            mRef = strcmpi(TfSub.scenario, sc) & strcmpi(TfSub.strategy_code, stratFilter);
        end
        Tref = TfSub(mRef, :);

        % Collect p-values across A1-A6 for Holm adjustment
        nV = numel(a1to6);
        recs = cell(1, nV);
        pRaws = zeros(1, nV);

        for vi = 1:nV
            vn = a1to6{vi};
            if isempty(stratFilter)
                mV = strcmpi(Tab.variant, vn) & strcmpi(Tab.scenario, sc);
            else
                mV = strcmpi(Tab.variant, vn) & strcmpi(Tab.scenario, sc) & strcmpi(Tab.strategy_code, stratFilter);
            end
            Tv = Tab(mV, :);
            assert(height(Tv) == height(Tref), 'Row mismatch for %s/%s', vn, sc);
            assert(isequal(Tv.seed, Tref.seed) && isequal(Tv.strategy_code, Tref.strategy_code) && ...
                   max(abs(Tv.strength - Tref.strength)) < 1e-9, 'Pairing mismatch for %s', vn);

            dComp = (Tv.completionRate - Tref.completionRate) * 100;
            dCRI  = Tv.CRI - Tref.CRI;
            dRt   = Tv.R_task - Tref.R_task;
            dRtm  = Tv.R_time - Tref.R_time;

            [cLo, cHi]     = bootCI(dComp, 2000);
            [criLo, criHi] = bootCI(dCRI, 2000);
            pRaws(vi)      = wilcoxonSignedRank(dCRI);

            recs{vi} = struct('vn', vn, 'mComp', mean(dComp), 'cLo', cLo, 'cHi', cHi, ...
                'mCRI', mean(dCRI), 'criLo', criLo, 'criHi', criHi, ...
                'mRt', mean(dRt), 'mRtm', mean(dRtm), 'solv', median(Tv.solver_ms_median));
        end
        pHolms = holmAdjust(pRaws);
        for vi = 1:nV
            r = recs{vi};
            fprintf('  %-20s | %+5.2f [%+5.2f,%+5.2f] | %+.4f [%+.4f,%+.4f] | %+.4f   | %+.4f   | %6.2fms | %.3e\n', ...
                r.vn, r.mComp, r.cLo, r.cHi, r.mCRI, r.criLo, r.criHi, r.mRt, r.mRtm, r.solv, pHolms(vi));
        end

        % A7 vs STAR-Realloc and vs BDTR
        if isempty(stratFilter)
            mA7 = strcmpi(Tab.variant, 'A7_affected_only_screen') & strcmpi(Tab.scenario, sc);
            mRe = strcmpi(TrSub.scenario, sc);
            mBd = strcmpi(TbSub.scenario, sc);
        else
            mA7 = strcmpi(Tab.variant, 'A7_affected_only_screen') & strcmpi(Tab.scenario, sc) & strcmpi(Tab.strategy_code, stratFilter);
            mRe = strcmpi(TrSub.scenario, sc) & strcmpi(TrSub.strategy_code, stratFilter);
            mBd = strcmpi(TbSub.scenario, sc) & strcmpi(TbSub.strategy_code, stratFilter);
        end
        Ta7 = Tab(mA7, :);
        Tre = TrSub(mRe, :);
        Tbd = TbSub(mBd, :);
        assert(isequal(Ta7.seed, Tre.seed) && isequal(Ta7.seed, Tbd.seed), 'A7 pairing mismatch.');

        fprintf('  --- %s Scenario: A7 (affected_only_screen) vs STAR-Realloc & vs BDTR ---\n', upper(sc));
        for cmp = {{'A7 - STAR-Realloc', Tre}, {'A7 - BDTR', Tbd}}
            lbl = cmp{1}{1};
            Tcmp = cmp{1}{2};
            dComp = (Ta7.completionRate - Tcmp.completionRate) * 100;
            dCRI  = Ta7.CRI - Tcmp.CRI;
            dRt   = Ta7.R_task - Tcmp.R_task;
            dRtm  = Ta7.R_time - Tcmp.R_time;
            [cLo, cHi]     = bootCI(dComp, 2000);
            [criLo, criHi] = bootCI(dCRI, 2000);
            pW = wilcoxonSignedRank(dCRI);
            fprintf('  %-20s | %+5.2f [%+5.2f,%+5.2f] | %+.4f [%+.4f,%+.4f] | %+.4f   | %+.4f   | %6.2fms | p=%.3e\n', ...
                lbl, mean(dComp), cLo, cHi, mean(dCRI), criLo, criHi, mean(dRt), mean(dRtm), median(Ta7.solver_ms_median), pW);
        end
    end
end
fprintf('\n');
end

function [c, cri, rt, rtm] = getMeans(T, m)
c   = mean(T.completionRate(m));
cri = mean(T.CRI(m));
rt  = mean(T.R_task(m));
rtm = mean(T.R_time(m));
end

function [lo, hi] = bootCI(d, nBoot)
nD = numel(d);
bm = zeros(nBoot, 1);
for b = 1:nBoot
    bm(b) = mean(d(randi(nD, nD, 1)));
end
lo = calcPrctile(bm, 2.5);
hi = calcPrctile(bm, 97.5);
end

function adj = holmAdjust(p)
n = numel(p);
[~, ord] = sort(p);
adj = zeros(1, n);
runMax = 0;
for k = 1:n
    v = (n - k + 1) * p(ord(k));
    if v > runMax; runMax = v; end
    adj(ord(k)) = min(1.0, runMax);
end
end

function p = wilcoxonSignedRank(d)
d = d(:);
d = d(abs(d) > 1e-12);
n = numel(d);
if n == 0; p = 1.0; return; end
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
    ranks(i:j) = 0.5 * (i + j);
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
if varW <= 0; p = 1.0; return; end
z = max(0, (abs(Wplus - muW) - 0.5) / sqrt(varW));
p = erfc(z / sqrt(2));
end

function val = calcPrctile(x, pct)
xs = sort(x(:));
n = numel(xs);
if n == 0; val = NaN; elseif n == 1; val = xs(1);
else
    pos = (pct / 100) * n + 0.5;
    if pos <= 1; val = xs(1);
    elseif pos >= n; val = xs(n);
    else
        lo = floor(pos); hi = ceil(pos);
        val = xs(lo) + (pos - lo) * (xs(hi) - xs(lo));
    end
end
end
