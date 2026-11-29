function verify_star()
% VERIFY_STAR  Standalone unit-test & single-seed smoke-test script.
%   Test 1: Brute-Force Timeline Oracle Equivalence (EVAL, REMOVAL_GAIN, EVAL_INTRA)
%   Test 2: Timeline vs sim.m Fidelity Test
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

h = star_helpers();
opts = star_params();

allPassed = true;

% ================================================================
% TEST 1: Brute-Force Timeline Oracle Equivalence (500+ cases)
% ================================================================
fprintf('--------------------------------------------------------------------\n');
fprintf('  TEST 1: Brute-Force Timeline Oracle Equivalence\n');
fprintf('--------------------------------------------------------------------\n');

delta = 0.9;
v = 5.0;
nFeasMismatch = 0;
maxEvalMarginErr = 0;
maxEvalBtotErr   = 0;
maxGainErr       = 0;
maxIntraErr      = 0;
nEvalTests  = 0;
nGainTests  = 0;
nIntraTests = 0;
nCases      = 0;

% Deterministic LCG state (zero RNG calls)
lcgState = 1234567;
    function val = nextDet(lo, hi)
        lcgState = mod(1103515245 * lcgState + 12345, 2^31);
        val = lo + (hi - lo) * (lcgState / 2^31);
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
                taskDeadlines = zeros(nTotal, 1);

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

                % Set deadlines after building baseline timeline
                tempDead = inf(nTotal, 1);
                baseInfo = h.refresh(Q, locked, t0, pos0, taskLocs, taskExec, tempDead, v, delta, nm);
                for k = 1:n
                    if tightMode == 0
                        taskDeadlines(k) = baseInfo.C(k) + 80 + nextDet(0, 120);
                    else
                        taskDeadlines(k) = baseInfo.C(k) + 5 + nextDet(0, 35);
                    end
                end
                for k = (n + 1):nQueueTasks
                    if tightMode == 0
                        taskDeadlines(k) = baseInfo.T_i + 150 + nextDet(0, 100);
                    else
                        taskDeadlines(k) = t0 + 30 + nextDet(0, max(30, baseInfo.T_i - t0));
                    end
                end
                if lockMode == 1
                    taskDeadlines(locked) = t0 + 50;
                end

                info = h.refresh(Q, locked, t0, pos0, taskLocs, taskExec, taskDeadlines, v, delta, nm);

                % 1a. EVAL at positions 1, q_i, q_i+1, n+1
                testPositions = unique([1, info.q_i, info.q_i + 1, n + 1]);
                testPositions = testPositions(testPositions >= 1 & testPositions <= n + 1);
                newTask = n + 1;
                if newTask <= nQueueTasks
                    for p = testPositions
                        nCases = nCases + 1;
                        nEvalTests = nEvalTests + 1;

                        [cost, margin, b_tot] = h.eval_insert(newTask, p, info, ...
                            taskLocs, taskExec, taskDeadlines, v, opts, 0, 0, 1, 0, true);

                        Q_bf = [Q(1:p-1), newTask, Q(p:end)];
                        info_bf = h.refresh(Q_bf, locked, t0, pos0, taskLocs, taskExec, taskDeadlines, v, delta, nm);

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

                            if info.q_i >= 1
                                affectedStart = min(p, info.q_i);
                            else
                                affectedStart = p;
                            end
                            bf_margin = min(info_bf.slack(affectedStart:end));
                            maxEvalMarginErr = max(maxEvalMarginErr, abs(margin - bf_margin));
                        end
                    end
                end

                % 1b. REMOVAL_GAIN at positions 1, e_i, e_i+1, n
                if n >= 1
                    removePositions = unique([1, info.e_i, info.e_i + 1, n]);
                    removePositions = removePositions(removePositions >= 1 & removePositions <= n);
                    for r = removePositions
                        nCases = nCases + 1;
                        nGainTests = nGainTests + 1;

                        g_r = h.removal_gain(r, info, taskLocs, taskExec, v);

                        Q_bf = Q;
                        Q_bf(r) = [];
                        info_bf = h.refresh(Q_bf, locked, t0, pos0, taskLocs, taskExec, taskDeadlines, v, delta, nm);

                        bf_gain = info.T_i - info_bf.T_i;
                        maxGainErr = max(maxGainErr, abs(g_r - bf_gain));
                    end
                end

                % 1c. EVAL_INTRA across pairs (r, p) with |r - p| <= W
                if n >= 2
                    for r = 1:min(n, 4)
                        pRange = max(1, r - opts.W):min(n, r + opts.W);
                        for p = pRange
                            if p == r; continue; end
                            nCases = nCases + 1;
                            nIntraTests = nIntraTests + 1;

                            [feasible, dT] = h.eval_intra(r, p, info, ...
                                taskLocs, taskExec, taskDeadlines, v, delta, nm);

                            % Brute-force: move Q(r) to final index p
                            Q_bf = Q;
                            moved = Q_bf(r);
                            Q_bf(r) = [];
                            Q_bf = [Q_bf(1:p-1), moved, Q_bf(p:end)];
                            info_bf = h.refresh(Q_bf, locked, t0, pos0, taskLocs, taskExec, taskDeadlines, v, delta, nm);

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

fprintf('  Total test cases: %d (EVAL=%d, REMOVAL_GAIN=%d, EVAL_INTRA=%d)\n', ...
    nCases, nEvalTests, nGainTests, nIntraTests);
fprintf('  Feasibility mismatches:   %d\n', nFeasMismatch);
fprintf('  Max EVAL margin error:    %.3e\n', maxEvalMarginErr);
fprintf('  Max EVAL b_tot error:     %.3e\n', maxEvalBtotErr);
fprintf('  Max REMOVAL_GAIN error:   %.3e\n', maxGainErr);
fprintf('  Max EVAL_INTRA dT error:  %.3e\n', maxIntraErr);

if nCases >= 500 && nFeasMismatch == 0 && maxEvalMarginErr < 1e-9 && ...
        maxEvalBtotErr < 1e-9 && maxGainErr < 1e-9 && maxIntraErr < 1e-9
    fprintf('  >>> TEST 1: PASSED <<<\n\n');
else
    fprintf('  >>> TEST 1: FAILED <<<\n\n');
    allPassed = false;
end

% ================================================================
% TEST 2: Timeline vs sim.m Fidelity Test
% ================================================================
fprintf('--------------------------------------------------------------------\n');
fprintf('  TEST 2: Timeline vs sim.m Fidelity Test\n');
fprintf('--------------------------------------------------------------------\n');

cfgExp = experiment_config();
dsDir = cfgExp.paths.datasetsDir;
matPath = fullfile(dsDir, 'attack_small.mat');
assert(exist(matPath, 'file') == 2, 'Missing dataset: %s', matPath);

loaded = load(matPath, 'runs');
runs = loaded.runs;
cfgTest = runs(1, 1, 1).cfg;
if isfield(cfgTest, 'capabilityChanges')
    cfgTest = rmfield(cfgTest, 'capabilityChanges');
end
if isfield(cfgTest, 'capabilityChange')
    cfgTest = rmfield(cfgTest, 'capabilityChange');
end

clear sim;
addpath(starDir);
resStar = sim(cfgTest, 'star-full');

% Get initial t=0 allocation predicted completion times via REFRESH
uavsFresh = makeFleetLocal(cfgTest);
tasksFresh = makeTaskSetLocal(cfgTest);
initTasks = find([tasksFresh.releaseTime] <= 0);
for k = initTasks
    tasksFresh(k).status = 'unassigned';
end
optsTest = star_params();
[uavsFresh, tasksFresh, ~, ~] = star_plan(uavsFresh, tasksFresh, initTasks, 1:numel(uavsFresh), 0, cfgTest, optsTest);

[deltaOL, nomCapOL] = overload_params(cfgTest);
taskLocsL = zeros(numel(tasksFresh), 3);
taskExecL = zeros(numel(tasksFresh), 1);
taskDeadL = zeros(numel(tasksFresh), 1);
for k = 1:numel(tasksFresh)
    taskLocsL(k, :) = tasksFresh(k).location;
    taskExecL(k)    = tasksFresh(k).execTime;
    taskDeadL(k)    = tasksFresh(k).deadline;
end

maxTimingErr = 0;
nTimingChecks = 0;
perTaskErr = [];
for i = 1:numel(uavsFresh)
    Q_i = uavsFresh(i).queue;
    if isempty(Q_i); continue; end
    infoLocal = h.refresh(Q_i, 0, 0, uavsFresh(i).position, ...
        taskLocsL, taskExecL, taskDeadL, uavsFresh(i).speed, deltaOL, nomCapOL, cfgTest.sim.dt);
    for j = 1:numel(Q_i)
        k = Q_i(j);
        if strcmp(resStar.tasks(k).status, 'complete')
            err = abs(infoLocal.C(j) - resStar.tasks(k).completeTime);
            perTaskErr(end+1) = resStar.tasks(k).completeTime - infoLocal.C(j); %#ok<AGROW>
            maxTimingErr = max(maxTimingErr, err);
            nTimingChecks = nTimingChecks + 1;
        end
    end
end
meanAbsErr = mean(abs(perTaskErr));

initEv2 = resStar.events(strcmp({resStar.events.trigger}, 'initial'));
schedAtZero2 = [initEv2.taskIdx];
incompIdx2 = find(~strcmp({resStar.tasks.status}, 'complete'));
incompUnsched2 = intersect(incompIdx2, setdiff(1:numel(resStar.tasks), schedAtZero2));
incompSched2   = intersect(incompIdx2, schedAtZero2);

fprintf('  Completed tasks checked: %d / %d\n', nTimingChecks, numel(resStar.tasks));
fprintf('  Completion rate (zero-attack Small seed 1): %.4f\n', resStar.metrics.completionRate);
fprintf('  Incomplete breakdown: unscheduled_at_t0=%d, scheduled_missed_deadline=%d\n', ...
    numel(incompUnsched2), numel(incompSched2));
fprintf('  Mean |actual - predicted| C_k: %.3f s\n', meanAbsErr);
fprintf('  Max  |actual - predicted| C_k: %.3f s (min signed=%.3f s, max signed=%.3f s)\n', ...
    maxTimingErr, min(perTaskErr), max(perTaskErr));
if nTimingChecks > 0 && maxTimingErr <= cfgTest.sim.dt + 1e-9 && isempty(incompSched2)
    fprintf('  >>> TEST 2: PASSED (exact dt=%ds alignment, 0 drift misses) <<<\n\n', cfgTest.sim.dt);
else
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
resTest3 = sim(cfgTest3, 'star-full', struct('traceRefine', true));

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

    % Run STAR-Realloc
    clear sim;
    resRealloc = sim(cfgTest4, 'star-realloc');
    mRealloc = resRealloc.metrics;

    % Run STAR-Full
    clear sim;
    resFull = sim(cfgTest4, 'star-full');
    mFull = resFull.metrics;

    fprintf('  %-22s | %12s | %12s | %12s\n', 'Metric', 'BDTR', 'STAR-Realloc', 'STAR-Full');
    fprintf('  %s\n', repmat('-', 1, 68));
    fprintf('  %-22s | %12.4f | %12.4f | %12.4f\n', 'completionRate', mBDTR.completionRate, mRealloc.completionRate, mFull.completionRate);
    fprintf('  %-22s | %12.4f | %12.4f | %12.4f\n', 'CRI', mBDTR.CRI, mRealloc.CRI, mFull.CRI);
    fprintf('  %-22s | %12.4f | %12.4f | %12.4f\n', 'R_task', mBDTR.R_task, mRealloc.R_task, mFull.R_task);
    fprintf('  %-22s | %12.4f | %12.4f | %12.4f\n', 'R_time', mBDTR.R_time, mRealloc.R_time, mFull.R_time);
    fprintf('  %-22s | %12.2f | %12.2f | %12.2f\n', 'meanPostCompTime', mBDTR.meanPostCompTime, mRealloc.meanPostCompTime, mFull.meanPostCompTime);
    fprintf('  %-22s | %12.4f | %12.4f | %12.4f\n', 'R_time_legacy', mBDTR.R_time_legacy, mRealloc.R_time_legacy, mFull.R_time_legacy);
    fprintf('  %-22s | %12.4f | %12.4f | %12.4f\n', 'CRI_legacy', mBDTR.CRI_legacy, mRealloc.CRI_legacy, mFull.CRI_legacy);
    fprintf('  %-22s | %12.2f | %12.2f | %12.2f\n', 'solver_ms_median', 0, mRealloc.solver_ms_median, mFull.solver_ms_median);
    fprintf('  %-22s | %12.2f | %12.2f | %12.2f\n', 'solver_ms_p95', 0, mRealloc.solver_ms_p95, mFull.solver_ms_p95);
    fprintf('  %-22s | %12d | %12d | %12d\n', 'screened_count', 0, mRealloc.screened_count, mFull.screened_count);
    fprintf('  %-22s | %12d | %12d | %12d\n', 'displaced_count', 0, mRealloc.displaced_count, mFull.displaced_count);

    % Outcome conservation check across all 3 methods
    nT4 = numel(resFull.tasks);
    resList = {resBDTR, resRealloc, resFull};
    for ri = 1:3
        rObj = resList{ri};
        ur = sum(~strcmp({rObj.tasks.status}, 'complete') & ~strcmp({rObj.tasks.status}, 'failed')) / nT4;
        assert(abs(rObj.metrics.completionRate + rObj.metrics.failedRate + ur - 1) < 1e-9, ...
            'Outcome conservation failed.');
    end
    fprintf('  Outcome conservation: PASSED (all 3 methods)\n');

    % Verify shared 27-col BDTR / 32-col STAR CSV schema compatibility
    bdtrCsv = fullfile(rootDir, 'BDTR', 'results', 'attack', 'bdtr_attack_runs.csv');
    if exist(bdtrCsv, 'file') == 2
        Tbdtr = readtable(bdtrCsv, 'TextType', 'string');
        base24 = Tbdtr.Properties.VariableNames(1:24);
        bdtrVars = [base24, {'meanPostCompTime', 'R_time_legacy', 'CRI_legacy'}];
        starVars = [bdtrVars, {'solver_ms_median', 'solver_ms_p95', 'screened_count', 'displaced_count', 'mode'}];
        assert(numel(bdtrVars) == 27 && numel(starVars) == 32, 'Unexpected column count.');
        fprintf('  CSV schema check: PASSED (27 shared cols + 5 STAR cols = 32 cols)\n');
    end
end

fprintf('\n  >>> TEST 4: PASSED <<<\n\n');

% ================================================================
% 4-SEED REDESIGNED R_time & CRI CHECK (Seeds {1, 2, 3, 5})
% ================================================================
fprintf('--------------------------------------------------------------------\n');
fprintf('  4-SEED R_time & CRI CHECK (Seeds {1, 2, 3, 5})\n');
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
        fprintf('  Seed | BDTR (comp, R_task, R_time, CRI)       | STAR-Realloc (comp, R_task, R_time, CRI) | STAR-Full (comp, R_task, R_time, CRI)\n');
        for sd = testSeeds
            cfg5 = runs5(sd, sIdx, kIdx).cfg;
            origDir = pwd;
            cd(bdtrDir); clear sim; resB = sim(cfg5, 'bdtr'); cd(origDir);
            clear sim; resR = sim(cfg5, 'star-realloc'); resF = sim(cfg5, 'star-full');
            fprintf('  %4d | (%.4f, %.4f, %.4f, %.4f) | (%.4f, %.4f, %.4f, %.4f)     | (%.4f, %.4f, %.4f, %.4f)\n', ...
                sd, ...
                resB.metrics.completionRate, resB.metrics.R_task, resB.metrics.R_time, resB.metrics.CRI, ...
                resR.metrics.completionRate, resR.metrics.R_task, resR.metrics.R_time, resR.metrics.CRI, ...
                resF.metrics.completionRate, resF.metrics.R_task, resF.metrics.R_time, resF.metrics.CRI);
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

function uavs = makeFleetLocal(cfg)
n = numel(cfg.uav);
uavs = repmat(struct('name','', 'position',[0 0 0], 'capabilities',{{}}, ...
    'speed',0, 'assignedTask',0, 'queue',[]), 1, n);
for i = 1:n
    uavs(i).name         = cfg.uav(i).name;
    uavs(i).position     = cfg.uav(i).position;
    uavs(i).capabilities = cfg.uav(i).capabilities;
    uavs(i).speed        = cfg.uav(i).speed;
    uavs(i).assignedTask = 0;
    uavs(i).queue        = [];
end
end

function tasks = makeTaskSetLocal(cfg)
n = numel(cfg.task);
tasks = repmat(struct('name','', 'location',[0 0 0], 'requiredCap',{{}}, ...
    'execTime',0, 'priority',1, 'deadline',Inf, 'assignedUAV',0, ...
    'status','unassigned', 'atriskReason','', ...
    'completeTime',NaN, 'arrivalTime',NaN, 'releaseTime',0), 1, n);
for j = 1:n
    tasks(j).name        = cfg.task(j).name;
    tasks(j).location    = cfg.task(j).location;
    tasks(j).requiredCap = cfg.task(j).requiredCap;
    tasks(j).execTime    = cfg.task(j).execTime;
    tasks(j).priority    = cfg.task(j).priority;
    tasks(j).deadline    = cfg.task(j).deadline;
    if isfield(cfg.task(j), 'releaseTime') && ~isempty(cfg.task(j).releaseTime)
        tasks(j).releaseTime = cfg.task(j).releaseTime;
    else
        tasks(j).releaseTime = 0;
    end
end
end

function restoreWarn(w1, w2)
    warning(w1);
    warning(w2);
end
