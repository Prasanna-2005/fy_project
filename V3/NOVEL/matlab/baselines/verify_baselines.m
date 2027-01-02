function verify_baselines()
% VERIFY_BASELINES  Checks for the equal-compute baselines in this folder.
%   1. The work-counting copies give exactly the plans of novel_plan and greedy_plan
%      (mission tasks and events identical), for all five triggers, Small and Large.
%   2. Multi-start randomised greedy and plain LNS are deterministic (same run twice).
%   3. After every planner call of NOVEL, whole-fleet greedy, multi-start greedy and
%      plain LNS, the queues are valid: consistent assignment, no task in two queues,
%      every waiting task on a capable UAV and on time (hard deadlines), and the task
%      being executed stays first in its queue (locked).
%   4. Work matching: reports baseline work / NOVEL work on the same replan.

here = fileparts(mfilename('fullpath'));
v3 = fileparts(fileparts(fileparts(here)));
warnState = warning('off', 'MATLAB:dispatcher:nameConflict');
restoreWarn = onCleanup(@() warning(warnState)); %#ok<NASGU>
addpath(here, fileparts(here), fullfile(v3, 'GREEDY', 'matlab'), fullfile(v3, 'shared', 'config'), ...
    fullfile(v3, 'shared', 'metrics'), fullfile(v3, 'BDTR', 'matlab'));

fprintf('1. Counting copies reproduce the frozen planners\n');
for sc = {'small', 'large'}
    ds = load(fullfile(v3, 'shared', 'datasets', ['mc_' sc{1} '.mat']), 'runs');
    for r = [1 2]
        for trig = 1:5
            cfg = ds.runs(r).cfg; cfg.novelSeed = ds.runs(r).seed;
            cfg.replanOnRelease = (trig == 2);
            periods = [0 0 60 30 10]; cfg.replanEverySec = periods(trig);
            a = novel_sim(cfg, 'novel'); b = baseline_sim(cfg, 'novel');
            assert(isequaln(a.tasks, b.tasks) && isequaln(a.events, b.events), 'novel_plan_counted differs');
            g = novel_sim(cfg, 'greedy-fleet'); h = baseline_sim(cfg, 'greedy-fleet');
            assert(isequaln(g.tasks, h.tasks) && isequaln(g.events, h.events), 'greedy_plan_counted differs');
            fprintf('  [PASS] %s run %d trigger %d: counted NOVEL = NOVEL, counted greedy = greedy\n', sc{1}, r, trig);
        end
    end
end

fprintf('2-4. Determinism, validity and work matching\n');
global CHECK_STATS %#ok<GVMIS>
for sc = {'small', 'large'}
    ds = load(fullfile(v3, 'shared', 'datasets', ['mc_' sc{1} '.mat']), 'runs');
    for trig = [2 5]
        for md = {'novel', 'greedy-fleet', 'ms-greedy', 'plain-lns'}
            CHECK_STATS = struct('calls', 0, 'bad', 0, 'lockMoved', 0, 'incapable', 0, 'late', 0, 'dup', 0, ...
                'work', 0, 'target', 0, 'minRatio', Inf);
            same = true;
            for r = 1:4
                cfg = ds.runs(r).cfg; cfg.novelSeed = ds.runs(r).seed;
                cfg.replanOnRelease = (trig == 2); cfg.replanEverySec = 10 * (trig == 5);
                x = check_baselines_sim(cfg, md{1});
                y = baseline_sim(cfg, md{1});
                same = same && isequaln(x.tasks, y.tasks);
                if r <= 2
                    z = baseline_sim(cfg, md{1});
                    assert(isequaln(y.tasks, z.tasks) && isequaln(y.work, z.work), 'not deterministic');
                end
            end
            c = CHECK_STATS;
            assert(same, 'checker changed the result');
            assert(c.bad == 0 && c.lockMoved == 0 && c.incapable == 0 && c.late == 0 && c.dup == 0, 'invalid plan');
            msg = '';
            if c.target > 0
                msg = sprintf(', work/target %.3f (min per call %.3f)', c.work / c.target, c.minRatio);
            end
            names = {'fail', 'release', 'p60', 'p30', 'p10'};
            fprintf('  [PASS] %s %s %-12s calls %4d, deterministic, queues valid%s\n', sc{1}, names{trig}, md{1}, c.calls, msg);
        end
    end
end
fprintf('VERIFY_BASELINES PASSED\n');
end
