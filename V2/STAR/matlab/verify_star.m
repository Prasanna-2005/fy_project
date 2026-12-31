function verify_star()
% VERIFY_STAR  Standalone unit-test & single-seed smoke-test script.
%   Test 1: Brute-Force Timeline Oracle Equivalence. Uses star_plan('__test_handles__')
%           to check the planner's own refreshFast, screenFast, evalInsertFast,
%           removalGainFast and evalIntraFast against an independent oracle.
%   Test 2: Shared BDTR Initialization and Payload-Failure Replanning
%   Test 3: Lexicographic Potential Monotonicity Test
%   Test 4: Single-Seed Smoke Test (Small seed 1 & Large seed 1, Random @ 0.55)

fprintf('\n');
fprintf('====================================================================\n');
fprintf('  STAR VERIFICATION SUITE\n');
fprintf('====================================================================\n\n');

starDir = fileparts(mfilename('fullpath'));
rootDir = fileparts(fileparts(starDir));
addpath(fullfile(rootDir, 'shared', 'config'));
addpath(fullfile(rootDir, 'shared', 'generators'));
addpath(starDir);

bdtrDir = fullfile(rootDir, 'BDTR', 'matlab');

w1 = warning('off', 'MATLAB:dispatcher:nameConflict');
w2 = warning('off', 'MATLAB:mpath:nameNonexistentOrNotADirectory');
cleanupWarn = onCleanup(@() restoreWarn(w1, w2)); %#ok<NASGU>

h = star_plan('__test_handles__');
opts = star_params();

allPassed = true;

% ================================================================
% TEST 1: Brute-Force Timeline Oracle Equivalence (star_plan fast routines)
% ================================================================
fprintf('--------------------------------------------------------------------\n');
fprintf('  TEST 1: Brute-Force Timeline Oracle Equivalence (star_plan fast routines)\n');
fprintf('--------------------------------------------------------------------\n');

dt = 1;
v = 5.0;
nFeasMismatch    = 0;
nScreenMismatch  = 0;
maxRefreshErr    = 0;
maxEvalMarginErr = 0;
maxEvalBtotErr   = 0;
maxGainErr       = 0;
maxIntraErr      = 0;
nRefreshTests = 0;
nScreenTests  = 0;
nEvalTests    = 0;
nGainTests    = 0;
nIntraTests   = 0;
nCases        = 0;

% Deterministic LCG state (zero RNG calls)
lcgState = 1234567;
    function val = nextDet(lo, hi)
        lcgState = mod(1103515245 * lcgState + 12345, 2^31);
        val = lo + (hi - lo) * (lcgState / 2^31);
    end

    % Independent brute-force timeline oracle (does not call star_plan)
    function bf = bfRefresh(Q_in, locked_in, t0_in, pos0_in, locs_in, exec_in, rawDl_in)
        nn = numel(Q_in);
        C_bf = zeros(1, nn);
        sl_bf = zeros(1, nn);
        curT = t0_in;
        for idx = 1:nn
            kj = Q_in(idx);
            if idx == 1
                dist = norm(locs_in(kj, :) - pos0_in);
                if locked_in > 0
                    tt = ceil(dist / (v * dt)) * dt;
                else
                    tt = max(0, ceil(dist / (v * dt)) - 1) * dt;
                end
            else
                dist = norm(locs_in(kj, :) - locs_in(Q_in(idx - 1), :));
                tt = ceil(dist / (v * dt)) * dt;
            end
            exj = ceil(exec_in(kj) / dt) * dt;
            curT = curT + tt + exj;
            C_bf(idx) = curT;
            dlj = rawDl_in(kj);
            if ~isinf(dlj)
                dlj = ceil(dlj / dt) * dt - dt;
            end
            sl_bf(idx) = dlj - curT;
        end
        bf.C = C_bf;
        bf.slack = sl_bf;
        if nn > 0
            bf.T_i = C_bf(nn);
        else
            bf.T_i = t0_in;
        end
        F_bf = inf(1, nn + 1);
        for idx = nn:-1:1
            F_bf(idx) = min(sl_bf(idx), F_bf(idx + 1));
        end
        bf.F = F_bf;
    end

nomCapList = [3, 5, 16];
for nm = nomCapList
    qSizes = unique([0, 1, max(0, nm - 2), nm - 1, nm, nm + 1, nm + 5]);
    for qs = qSizes
        for tightMode = [0, 1]  % 0 = generous deadlines, 1 = tight deadlines (tests infeasibility)
            for lockMode = [0, 1]  % 0 = idle/in-transit, 1 = locked task at t0 > 0
                n = qs;
                nTotal = n + 4;
                taskLocs = zeros(nTotal, 3);
                taskExec = zeros(nTotal, 1);
                rawDeadlines = zeros(nTotal, 1);

                for k = 1:nTotal
                    taskLocs(k, :) = [nextDet(0, 100), nextDet(0, 100), nextDet(0, 25)];
                    taskExec(k)    = 16 + mod(k * 3 + qs, 9);
                end

                Q = 1:n;
                if lockMode == 1
                    locked = nTotal;
                    t0 = 10 + nextDet(0, 20);
                    pos0 = taskLocs(locked, :);
                    nQueueTasks = nTotal - 1;
                else
                    locked = 0;
                    t0 = 0;
                    pos0 = [nextDet(0, 50), nextDet(0, 50), 0];
                    nQueueTasks = nTotal;
                end

                % Precompute fast matrices exactly as star_plan.m does
                dx_all = taskLocs(:, 1) - taskLocs(:, 1)';
                dy_all = taskLocs(:, 2) - taskLocs(:, 2)';
                dz_all = taskLocs(:, 3) - taskLocs(:, 3)';
                D_dist = sqrt(dx_all.^2 + dy_all.^2 + dz_all.^2);
                D_tt_i = ceil(D_dist / (v * dt)) * dt;
                d_anc  = sqrt(sum((taskLocs - pos0).^2, 2))';
                if locked > 0
                    D_anc_i = ceil(d_anc / (v * dt)) * dt;
                else
                    D_anc_i = max(0, ceil(d_anc / (v * dt)) - 1) * dt;
                end
                tauNom = ceil(taskExec / dt) * dt;

                % Set deadlines after building baseline timeline
                tempDead = inf(nTotal, 1);
                baseInfo = bfRefresh(Q, locked, t0, pos0, taskLocs, taskExec, tempDead);
                for k = 1:n
                    if tightMode == 0
                        rawDeadlines(k) = baseInfo.C(k) + 80 + nextDet(0, 120);
                    else
                        rawDeadlines(k) = baseInfo.C(k) + 5 + nextDet(0, 35);
                    end
                end
                for k = (n + 1):nQueueTasks
                    if tightMode == 0
                        rawDeadlines(k) = baseInfo.T_i + 150 + nextDet(0, 100);
                    else
                        rawDeadlines(k) = t0 + 30 + nextDet(0, max(30, baseInfo.T_i - t0));
                    end
                end
                if lockMode == 1
                    rawDeadlines(locked) = t0 + 50;
                end
                taskDeadlines = ceil(rawDeadlines / dt) * dt - dt;
                taskDeadlines(isinf(rawDeadlines)) = Inf;

                % 1a. refreshFast vs brute-force oracle
                nRefreshTests = nRefreshTests + 1;
                info = h.refresh(Q, locked, t0, D_anc_i, D_tt_i, tauNom, taskDeadlines);
                bf0  = bfRefresh(Q, locked, t0, pos0, taskLocs, taskExec, rawDeadlines);
                if n > 0
                    maxRefreshErr = max([maxRefreshErr, ...
                        max(abs(info.C - bf0.C)), ...
                        max(abs(info.slack - bf0.slack)), ...
                        max(abs(info.F(1:n) - bf0.F(1:n))), ...
                        abs(info.T_i - bf0.T_i)]);
                else
                    maxRefreshErr = max(maxRefreshErr, abs(info.T_i - bf0.T_i));
                end

                % 1b. screenFast vs brute-force oracle
                nScreenTests = nScreenTests + 1;
                scrDeadlines = taskDeadlines;
                scrRawDl     = rawDeadlines;
                if tightMode == 1 && n >= 2
                    scrRawDl(Q(end)) = t0 + 1;
                    scrDeadlines(Q(end)) = ceil(scrRawDl(Q(end)) / dt) * dt - dt;
                end
                [Q_scr, U_scr] = h.screen(Q, locked, t0, D_anc_i, D_tt_i, tauNom, scrDeadlines);
                bf_scr = bfRefresh(Q_scr, locked, t0, pos0, taskLocs, taskExec, scrRawDl);
                if ~all(bf_scr.slack >= -1e-11) || numel(Q_scr) + numel(U_scr) ~= n || ...
                        ~isequal(sort([Q_scr, U_scr]), sort(Q))
                    nScreenMismatch = nScreenMismatch + 1;
                end

                % 1c. evalInsertFast around the former queue-capacity boundary and at the ends
                testPositions = unique([1, n + 1 - nm, n + 2 - nm, n + 1]);
                testPositions = testPositions(testPositions >= 1 & testPositions <= n + 1);
                newTask = n + 1;
                if newTask <= nQueueTasks
                    for p = testPositions
                        nCases = nCases + 1;
                        nEvalTests = nEvalTests + 1;

                        [cost, margin, b_tot] = h.eval_insert(newTask, p, info, ...
                            D_anc_i, D_tt_i, tauNom, taskDeadlines, opts, 0, 1, 0);

                        Q_bf = [Q(1:p-1), newTask, Q(p:end)];
                        info_bf = bfRefresh(Q_bf, locked, t0, pos0, taskLocs, taskExec, rawDeadlines);

                        bf_feasible = all(info_bf.slack >= 0);
                        star_feasible = (cost < Inf);

                        if star_feasible ~= bf_feasible
                            minSlackAbs = min(abs(info_bf.slack));
                            if minSlackAbs > 1e-11
                                nFeasMismatch = nFeasMismatch + 1;
                                fprintf('  EVAL MISMATCH: nm=%d n=%d p=%d tight=%d lock=%d STAR=%d BF=%d minSlack=%.3e\n', ...
                                    nm, n, p, tightMode, lockMode, star_feasible, bf_feasible, min(info_bf.slack));
                            end
                        end

                        if star_feasible && bf_feasible
                            bf_btot = info_bf.T_i - info.T_i;
                            maxEvalBtotErr = max(maxEvalBtotErr, abs(b_tot - bf_btot));

                            affectedStart = p;
                            bf_margin = min(info_bf.slack(affectedStart:end));
                            maxEvalMarginErr = max(maxEvalMarginErr, abs(margin - bf_margin));
                        end
                    end
                end

                % 1d. removalGainFast at the start, intermediate positions, and the end
                if n >= 1
                    removePositions = unique([1, n - nm, n - nm + 1, n]);
                    removePositions = removePositions(removePositions >= 1 & removePositions <= n);
                    for r = removePositions
                        nCases = nCases + 1;
                        nGainTests = nGainTests + 1;

                        g_r = h.removal_gain(r, info, D_anc_i, D_tt_i);

                        Q_bf = Q;
                        Q_bf(r) = [];
                        info_bf = bfRefresh(Q_bf, locked, t0, pos0, taskLocs, taskExec, rawDeadlines);

                        bf_gain = info.T_i - info_bf.T_i;
                        maxGainErr = max(maxGainErr, abs(g_r - bf_gain));
                    end
                end

                % 1e. evalIntraFast across pairs (r, p) with |r - p| <= W
                if n >= 2
                    for r = 1:min(n, 4)
                        pRange = max(1, r - opts.W):min(n, r + opts.W);
                        for p = pRange
                            if p == r; continue; end
                            nCases = nCases + 1;
                            nIntraTests = nIntraTests + 1;

                            [feasible, dT] = h.eval_intra(r, p, info, ...
                                D_anc_i, D_tt_i, tauNom, taskDeadlines);

                            % Brute-force: move Q(r) to final index p
                            Q_bf = Q;
                            moved = Q_bf(r);
                            Q_bf(r) = [];
                            Q_bf = [Q_bf(1:p-1), moved, Q_bf(p:end)];
                            info_bf = bfRefresh(Q_bf, locked, t0, pos0, taskLocs, taskExec, rawDeadlines);

                            bf_feasible = all(info_bf.slack >= 0);
                            if feasible ~= bf_feasible
                                if min(abs(info_bf.slack)) > 1e-11
                                    nFeasMismatch = nFeasMismatch + 1;
                                    fprintf('  INTRA MISMATCH: nm=%d n=%d r=%d p=%d STAR=%d BF=%d\n', ...
                                        nm, n, r, p, feasible, bf_feasible);
                                end
                            end

                            if feasible && bf_feasible
                                bf_dT = info_bf.T_i - info.T_i;
                                maxIntraErr = max(maxIntraErr, abs(dT - bf_dT));
                            end
                        end
                    end
                end
            end
        end
    end
end

fprintf('  Total test cases: %d (REFRESH=%d, SCREEN=%d, EVAL=%d, REMOVAL_GAIN=%d, EVAL_INTRA=%d)\n', ...
    nCases + nRefreshTests + nScreenTests, nRefreshTests, nScreenTests, nEvalTests, nGainTests, nIntraTests);
fprintf('  Feasibility mismatches:   %d (screen mismatches: %d)\n', nFeasMismatch, nScreenMismatch);
fprintf('  Max REFRESH error:        %.3e\n', maxRefreshErr);
fprintf('  Max EVAL margin error:    %.3e\n', maxEvalMarginErr);
fprintf('  Max EVAL b_tot error:     %.3e\n', maxEvalBtotErr);
fprintf('  Max REMOVAL_GAIN error:   %.3e\n', maxGainErr);
fprintf('  Max EVAL_INTRA dT error:  %.3e\n', maxIntraErr);

if nCases >= 500 && nFeasMismatch == 0 && nScreenMismatch == 0 && maxRefreshErr < 1e-9 && ...
        maxEvalMarginErr < 1e-9 && maxEvalBtotErr < 1e-9 && maxGainErr < 1e-9 && maxIntraErr < 1e-9
    fprintf('  >>> TEST 1: PASSED <<<\n\n');
else
    fprintf('  >>> TEST 1: FAILED <<<\n\n');
    allPassed = false;
end

% ================================================================
% TEST 2: Shared BDTR Initialization and Payload-Failure Replanning
% ================================================================
fprintf('--------------------------------------------------------------------\n');
fprintf('  TEST 2: Shared BDTR Initialization and Payload-Failure Replanning\n');
fprintf('--------------------------------------------------------------------\n');

cfgExp = experiment_config();
dsDir = cfgExp.paths.datasetsDir;
matPath = fullfile(dsDir, 'attack_small.mat');
assert(exist(matPath, 'file') == 2, 'Missing dataset: %s', matPath);

loaded = load(matPath, 'runs');
runs = loaded.runs;

test2Seeds = [1, 2, 5];
test2Cells = [1 2; 2 1; 3 3];  % strategy index, strength index
test2OrigDir = pwd;
try
    for scCell2 = {'small', 'large'}
        sc2 = scCell2{1};
        loaded2 = load(fullfile(dsDir, sprintf('attack_%s.mat', sc2)), 'runs');
        for k2 = 1:numel(test2Seeds)
            item2 = loaded2.runs(test2Seeds(k2), test2Cells(k2,1), test2Cells(k2,2));
            c2 = item2.cfg;

            cd(bdtrDir); clear sim; b2 = sim(c2, 'bdtr'); cd(test2OrigDir);
            addpath(starDir); clear sim; s2 = sim(c2, 'star-realloc');

            initB = b2.events(strcmp({b2.events.trigger}, 'initial'));
            initS = s2.events(strcmp({s2.events.trigger}, 'initial'));
            nInit2 = sum([c2.task.releaseTime] <= 0);
            assert(~isempty(initB), 'No initial allocation recorded for %s seed %d.', sc2, item2.seed);
            assert(isequal(initB, initS), 'Initial allocations differ for %s seed %d.', sc2, item2.seed);
            assert(all([initS.time] == 0) && all([c2.task([initS.taskIdx]).releaseTime] <= 0), ...
                'Initial allocation contains a non-initial task.');

            degB = b2.events(strcmp({b2.events.trigger}, 'degradation'));
            degS = s2.events(strcmp({s2.events.trigger}, 'degradation'));
            assert(~isempty(degS) && isequal(degB, degS), ...
                'Payload-failure events differ or are missing for %s seed %d.', sc2, item2.seed);
            firstFail = degS(1).time;

            % Before the first payload failure, task releases and assignments are identical.
            preB = b2.events([b2.events.time] < firstFail);
            preS = s2.events([s2.events.time] < firstFail);
            assert(isequal(preB, preS), 'BDTR and STAR differ before the first failure for %s seed %d.', sc2, item2.seed);

            % Exactly one planner call per payload-failure event; all STAR replanning is at those times.
            assert(numel(s2.solverTimes) == numel(degS), ...
                'Planner calls (%d) do not match payload failures (%d).', numel(s2.solverTimes), numel(degS));
            planIdx = false(size(s2.events));
            for e2 = 1:numel(s2.events)
                planIdx(e2) = strncmp(char(s2.events(e2).reason), 'STAR-', 5);
            end
            planEv = s2.events(planIdx);
            assert(~isempty(planEv), 'No STAR replanning events recorded for %s seed %d.', sc2, item2.seed);
            assert(all(ismember([planEv.time], [degS.time])), ...
                'STAR replanned at a time without a payload failure for %s seed %d.', sc2, item2.seed);

            fprintf('  %-5s seed %d | initial tasks: %d/%d identical | releases before first failure: identical | failures: %d | planner calls: %d\n', ...
                upper(sc2), item2.seed, numel(initS), nInit2, numel(degS), numel(s2.solverTimes));
        end

        % With no payload failures, STAR never plans and matches BDTR for the whole mission.
        c0 = loaded2.runs(1, 1, 2).cfg;
        for fn2 = {'capabilityChanges', 'capabilityChange'}
            if isfield(c0, fn2{1}); c0 = rmfield(c0, fn2{1}); end
        end
        cd(bdtrDir); clear sim; b0 = sim(c0, 'bdtr'); cd(test2OrigDir);
        addpath(starDir); clear sim; s0 = sim(c0, 'star-realloc');
        assert(isempty(s0.solverTimes), 'STAR planned during a run without payload failures.');
        assert(isequal(b0.events, s0.events), 'No-failure events differ for %s.', sc2);
        assert(isequal({b0.tasks.status}, {s0.tasks.status}) && ...
            isequaln([b0.tasks.completeTime], [s0.tasks.completeTime]) && ...
            isequaln([b0.tasks.assignedUAV], [s0.tasks.assignedUAV]), ...
            'No-failure task outcomes differ for %s.', sc2);
        fprintf('  %-5s seed 1 | no payload failures: 0 planner calls, identical to BDTR\n', upper(sc2));
    end
    fprintf('  >>> TEST 2: PASSED <<<\n\n');
catch err2
    cd(test2OrigDir);
    fprintf('  %s\n', err2.message);
    fprintf('  >>> TEST 2: FAILED <<<\n\n');
    allPassed = false;
end

% ================================================================
% TEST 3: Lexicographic Potential Monotonicity Test
% ================================================================
fprintf('--------------------------------------------------------------------\n');
fprintf('  TEST 3: Lexicographic Potential Monotonicity Test\n');
fprintf('--------------------------------------------------------------------\n');

cfgTest3 = runs(1, 1, 3).cfg;  % seed 1, Random, strength 0.70
clear sim;
addpath(starDir);
resTest3 = sim(cfgTest3, 'star-realloc', struct('traceRefine', true));

totalSteps = 0;
violations = 0;
countIntra = 0;
countInter = 0;
countDefRec = 0;
for cIdx = 1:numel(resTest3.refineTraces)
    tr = resTest3.refineTraces{cIdx};
    for sIdx = 1:numel(tr)
        totalSteps = totalSteps + 1;
        lb = tr(sIdx).before;
        la = tr(sIdx).after;
        if strcmp(tr(sIdx).kind, 'intra'); countIntra = countIntra + 1; end
        if strcmp(tr(sIdx).kind, 'inter'); countInter = countInter + 1; end
        if strcmp(tr(sIdx).kind, 'deferred_recovery'); countDefRec = countDefRec + 1; end

        strictDec = (la(1) < lb(1)) || ...
                    (la(1) == lb(1) && la(2) < lb(2)) || ...
                    (la(1) == lb(1) && la(2) == lb(2) && la(3) < lb(3) - 1e-9);
        if ~strictDec
            violations = violations + 1;
            fprintf('  VIOLATION call %d step %d (%s): before=(%.2f, %.0f, %.6f) after=(%.2f, %.0f, %.6f)\n', ...
                cIdx, sIdx, tr(sIdx).kind, lb(1), lb(2), lb(3), la(1), la(2), la(3));
        end
    end
end

fprintf('  Stressed run: Small seed 1, Random @ 0.70\n');
fprintf('  Total REFINE steps traced: %d (intra=%d, inter=%d, deferred_recovery=%d)\n', ...
    totalSteps, countIntra, countInter, countDefRec);
fprintf('  Lexicographic monotonicity violations: %d\n', violations);

if totalSteps > 0 && violations == 0
    fprintf('  >>> TEST 3: PASSED <<<\n\n');
else
    fprintf('  >>> TEST 3: FAILED <<<\n\n');
    allPassed = false;
end

% ================================================================
% TEST 4: Single-Seed Smoke Test (Small & Large seed 1, Random @ 0.55)
% ================================================================
fprintf('--------------------------------------------------------------------\n');
fprintf('  TEST 4: Single-Seed Smoke Test\n');
fprintf('--------------------------------------------------------------------\n');

scenarios = {'small', 'large'};
for scIdx = 1:numel(scenarios)
    scName = scenarios{scIdx};
    matPath4 = fullfile(dsDir, sprintf('attack_%s.mat', scName));
    loaded4 = load(matPath4, 'runs');
    item4 = loaded4.runs(1, 1, 2);  % seed 1, Random, strength 0.55
    cfgTest4 = item4.cfg;

    fprintf('\n  ---- %s Scenario (seed %d, Random @ 0.55) ----\n', upper(scName), item4.seed);

    % Run BDTR (cd into bdtrDir so pwd resolves BDTR/matlab/sim.m)
    origDir = pwd;
    cd(bdtrDir);
    clear sim;
    resBDTR = sim(cfgTest4, 'bdtr');
    mBDTR = resBDTR.metrics;
    cd(origDir);

    % Run STAR
    clear sim;
    resRealloc = sim(cfgTest4, 'star-realloc');
    mRealloc = resRealloc.metrics;

    fprintf('  %-22s | %12s | %12s\n', 'Metric', 'BDTR', 'STAR');
    fprintf('  %s\n', repmat('-', 1, 53));
    smokeMetrics = {'completionRate', 'CRI', 'meanPostCompTime', 'R_task', 'R_time', 'R_time_legacy', 'CRI_legacy'};
    for sm2 = 1:numel(smokeMetrics)
        mn2 = smokeMetrics{sm2};
        fprintf('  %-22s | %12.4f | %12.4f\n', mn2, mBDTR.(mn2), mRealloc.(mn2));
    end
    fprintf('  %-22s | %12s | %12.4f\n', 'solver_ms_median', 'N/A', mRealloc.solver_ms_median);
    fprintf('  %-22s | %12s | %12.4f\n', 'solver_ms_p95', 'N/A', mRealloc.solver_ms_p95);
    fprintf('  %-22s | %12s | %12d\n', 'screened_count', 'N/A', mRealloc.screened_count);
    fprintf('  %-22s | %12s | %12d\n', 'displaced_count', 'N/A', mRealloc.displaced_count);

    % Outcome conservation check across both methods
    nT4 = numel(resRealloc.tasks);
    resList = {resBDTR, resRealloc};
    for ri = 1:numel(resList)
        rObj = resList{ri};
        ur = sum(~strcmp({rObj.tasks.status}, 'complete') & ~strcmp({rObj.tasks.status}, 'failed')) / nT4;
        assert(abs(rObj.metrics.completionRate + rObj.metrics.failedRate + ur - 1) < 1e-9, ...
            'Outcome conservation failed.');
    end
    fprintf('  Outcome conservation: PASSED (both methods)\n');

    % Verify shared BDTR / STAR CSV schema compatibility
    bdtrCsv = fullfile(rootDir, 'BDTR', 'results', 'attack', 'bdtr_attack_runs.csv');
    starCsv = fullfile(rootDir, 'STAR', 'results', 'attack', 'star_realloc_attack_runs.csv');
    ablCsv  = fullfile(rootDir, 'STAR', 'results', 'ablations', 'star_ablation_runs.csv');
    if exist(bdtrCsv, 'file') == 2 && exist(starCsv, 'file') == 2 && exist(ablCsv, 'file') == 2
        Tbdtr = readtable(bdtrCsv, 'TextType', 'string');
        Tstar = readtable(starCsv, 'TextType', 'string');
        Tabl  = readtable(ablCsv,  'TextType', 'string');
        % Alias columns (add_metric_aliases.m) are optional and ignored here.
        [~, aliasNames] = add_metric_aliases();
        dropAliases = @(T) T(:, setdiff(T.Properties.VariableNames, {aliasNames.new}, 'stable'));
        Tbdtr = dropAliases(Tbdtr); Tstar = dropAliases(Tstar); Tabl = dropAliases(Tabl);
        bdtrVars = Tbdtr.Properties.VariableNames;
        starVars = [bdtrVars, {'solver_ms_median', 'solver_ms_p95', 'screened_count', 'displaced_count', 'mode'}];
        nShared = numel(bdtrVars);
        assert(numel(Tstar.Properties.VariableNames) == numel(starVars) && ...
            isequal(Tstar.Properties.VariableNames, starVars), 'Unexpected STAR CSV schema.');
        ablShared = setdiff(starVars, {'overloadExecSteps', 'overloadUavSteps', 'overloadActivations'}, 'stable');
        assert(isequal(Tabl.Properties.VariableNames, [ablShared, {'variant'}]), 'Unexpected ablation CSV schema.');
        csvList = {Tbdtr, Tstar, Tabl};
        for q2 = 1:numel(csvList)
            Tq = csvList{q2};
            assert(all(Tq.timing_window_min_s == cfgExp.attack.timingWindowSec(1)) && ...
                all(Tq.timing_window_max_s == cfgExp.attack.timingWindowSec(2)), ...
                'Unexpected attack window in result CSV.');
        end
        fprintf('  CSV schema check: PASSED (%d shared cols + 5 STAR cols = %d cols; absolute attack window in seconds)\n', ...
            nShared, numel(starVars));
    end
end

fprintf('\n  >>> TEST 4: PASSED <<<\n\n');

% ================================================================
% 4-SEED COMPLETION & COMPLETION-TIMELINESS CHECK (Seeds {1, 2, 3, 5})
% ================================================================
fprintf('--------------------------------------------------------------------\n');
fprintf('  4-SEED COMPLETION & COMPLETION-TIMELINESS CHECK (Seeds {1, 2, 3, 5})\n');
fprintf('--------------------------------------------------------------------\n');

testSeeds = [1, 2, 3, 5];
testConfigs = { {1, 2, 'Random @ 0.55'}, {3, 3, 'Direct @ 0.70'} };
for scCell = {'small', 'large'}
    scName5 = scCell{1};
    loaded5 = load(fullfile(dsDir, sprintf('attack_%s.mat', scName5)), 'runs');
    runs5 = loaded5.runs;
    for tcIdx = 1:numel(testConfigs)
        tc = testConfigs{tcIdx};
        sIdx = tc{1}; kIdx = tc{2}; desc = tc{3};
        fprintf('\n  %s | %s:\n', upper(scName5), desc);
        fprintf('  Seed | BDTR (comp, feasible, timeliness) | STAR (comp, feasible, timeliness)\n');
        for sd = testSeeds
            cfg5 = runs5(sd, sIdx, kIdx).cfg;
            origDir = pwd;
            cd(bdtrDir); clear sim; resB = sim(cfg5, 'bdtr'); cd(origDir);
            clear sim; resR = sim(cfg5, 'star-realloc');
            fprintf('  %4d | (%.4f, %.4f, %.4f)      | (%.4f, %.4f, %.4f)\n', ...
                sd, ...
                resB.metrics.completionRate, resB.metrics.completionRateFeasible, resB.metrics.CRI, ...
                resR.metrics.completionRate, resR.metrics.completionRateFeasible, resR.metrics.CRI);
        end
    end
end
fprintf('\n');

% ================================================================
% FINAL SUMMARY
% ================================================================
fprintf('====================================================================\n');
if allPassed
    fprintf('  ALL TESTS PASSED\n');
else
    fprintf('  SOME TESTS FAILED — see above for details\n');
end
fprintf('====================================================================\n\n');

end

%% ======================= LOCAL HELPERS =======================

function restoreWarn(w1, w2)
    warning(w1);
    warning(w2);
end
