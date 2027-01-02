function verify_novel()
% VERIFY_NOVEL  Checks for the NOVEL planner.
%   1. novel_sim in mode 'greedy-fleet' gives exactly greedy_sim's results, so the
%      simulator around the planner is the same as the greedy baseline's.
%   2. novel_plan with every component switched off returns exactly the
%      whole-fleet greedy plan.
%   3. After every NOVEL plan the queues are consistent: no task is in two
%      queues, queues and task status agree, every queued task is on a UAV that
%      can do it.
%   4. The same run twice gives identical results (deterministic LNS).
%   5. Each ablation variant runs without error.

here = fileparts(mfilename('fullpath'));
v3 = fileparts(fileparts(here));
warnState = warning('off', 'MATLAB:dispatcher:nameConflict');
restoreWarn = onCleanup(@() warning(warnState)); %#ok<NASGU>
addpath(here, fullfile(v3, 'GREEDY', 'matlab'), fullfile(v3, 'shared', 'config'), ...
    fullfile(v3, 'shared', 'metrics'), fullfile(v3, 'BDTR', 'matlab'), fullfile(v3, 'demo', 'matlab'));

off = struct('useRegret', false, 'useDrop', false, 'useScarcity', false, 'useLNS', false);
variants = {struct(), struct('useRegret', false), struct('useDrop', false), ...
    struct('useScarcity', false), struct('useLNS', false), struct('capacityMode', 'hard'), off};

for sc = {'small', 'large'}
    ds = load(fullfile(v3, 'shared', 'datasets', ['mc_' sc{1} '.mat']), 'runs');
    for r = [1 2]
      for trig = 1:5
        cfg = ds.runs(r).cfg; cfg.logTrace = true; cfg.novelSeed = ds.runs(r).seed;
        cfg.replanOnRelease = (trig == 2);
        periods = [0 0 60 30 10]; cfg.replanEverySec = periods(trig);

        g = greedy_sim(cfg, 'greedy-fleet');
        b = novel_sim(cfg, 'greedy-fleet');
        assert(isequaln(g.tasks, b.tasks) && isequaln(g.trace, b.trace) && isequaln(g.events, b.events), ...
            'novel_sim engine differs from greedy_sim.');

        a1 = novel_sim(cfg, 'novel', off);
        assert(isequaln(g.tasks, a1.tasks) && isequaln(g.trace, a1.trace), ...
            'NOVEL with all components off differs from whole-fleet greedy.');

        n1 = novel_sim(cfg, 'novel');
        n2 = novel_sim(cfg, 'novel');
        assert(isequaln(n1.tasks, n2.tasks) && isequaln(n1.trace, n2.trace), 'NOVEL is not deterministic.');

        for v = 1:numel(variants)
            x = novel_sim(cfg, 'novel', variants{v});
            checkQueues(x);
        end
        fprintf('[PASS] %s run %d trigger %d: engine = greedy_sim, all-off = greedy-fleet, deterministic, queues valid. greedy %.4f, novel %.4f\n', ...
            sc{1}, r, trig, g.metrics.completionRate, n1.metrics.completionRate);
      end
    end
end
fprintf('VERIFY_NOVEL PASSED\n');
end

function checkQueues(x)
tr = x.trace;
for k = 1:tr.n
    q = [tr.queue{k}{:}];
    assert(numel(q) == numel(unique(q)), 'A task is in two queues.');
    assert(isequal(sort(q), find(strcmp(tr.status{k}, 'assigned'))), 'Queues and task status disagree.');
    for i = 1:numel(tr.queue{k})
        for j = tr.queue{k}{i}
            if j == tr.assigned{k}(i) && tr.onStation{k}(j) == i, continue; end
            req = x.tasks(j).requiredCap;
            assert(all(ismember(req, tr.caps{k}{i})) || ~strcmp(tr.status{k}{j}, 'assigned'), 'Wrong payload.');
        end
    end
end
end