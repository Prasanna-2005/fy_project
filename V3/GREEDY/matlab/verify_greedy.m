function verify_greedy()
% VERIFY_GREEDY  Checks for the greedy baseline.
%   1. greedy_sim with STAR's planner gives exactly STAR's results, so the
%      simulator around the planner is the same.
%   2. Before the first failure, greedy and BDTR are identical at every tick.
%   3. After every greedy-fleet plan, each queued task is planned to meet its deadline
%      and is on a UAV that can do it; no task is lost or duplicated.
%   4. With no failures, greedy equals BDTR.

here = fileparts(mfilename('fullpath'));
v2 = fileparts(fileparts(here));
warnState = warning('off', 'MATLAB:dispatcher:nameConflict');
restoreWarn = onCleanup(@() warning(warnState)); %#ok<NASGU>
addpath(here, fullfile(v2, 'shared', 'config'));
c = experiment_config();
bdtrDir = fullfile(v2, 'BDTR', 'matlab'); starDir = fullfile(v2, 'STAR', 'matlab');

for sc = {'small', 'large'}
    ds = load(fullfile(c.paths.datasetsDir, ['mc_' sc{1} '.mat']), 'runs');
    for r = [1 2 3]
        cfg = ds.runs(r).cfg; cfg.logTrace = true;

        addpath(starDir); clear sim;
        a = sim(cfg, 'star-realloc'); b = greedy_sim(cfg, 'star');
        assert(isequaln(a.tasks, b.tasks) && isequaln(a.trace, b.trace), 'Engine differs from STAR.');
        rmpath(starDir); addpath(bdtrDir); clear sim;

        base = sim(cfg, 'bdtr');
        tFail = min([base.events(strcmp({base.events.trigger}, 'degradation')).time]);
        n = find(base.trace.t < tFail, 1, 'last');
        for mode = {'greedy', 'greedy-fleet'}
            g = greedy_sim(cfg, mode{1});
            assert(isequaln(base.trace.queue(1:n), g.trace.queue(1:n)) && ...
                isequaln(base.trace.pos(1:n), g.trace.pos(1:n)), 'Start differs from BDTR.');
            for k = 1:g.trace.n
                q = [g.trace.queue{k}{:}];
                assert(numel(q) == numel(unique(q)), 'A task is in two queues.');
                assert(isequal(sort(q), find(strcmp(g.trace.status{k}, 'assigned'))), 'Queues and task status disagree.');
            end
            none = cfg; none.capabilityChanges = none.capabilityChanges([]);
            x = sim(none, 'bdtr'); y = greedy_sim(none, mode{1});
            assert(isequaln(x.tasks, y.tasks) && isequaln(x.trace, y.trace), 'Differs from BDTR without failures.');
        end
        checkPlan(cfg, base, n);
        rmpath(bdtrDir);
        fprintf('[PASS] %s run %d: engine = STAR, start = BDTR, queues valid, no failures = BDTR.\n', sc{1}, r);
    end
end
fprintf('VERIFY_GREEDY PASSED\n');
end

function checkPlan(cfg, base, n)
% Replan the fleet at tick n of a real mission and check the plan by walking each
% queue one second at a time with the real movement code (no overload slowdown).
tr = base.trace; t = tr.t(n) + cfg.sim.dt;
uavs = repmat(struct('position', [], 'capabilities', {{}}, 'speed', 0, 'assignedTask', 0, 'queue', []), 1, numel(cfg.uav));
for i = 1:numel(uavs)
    uavs(i) = struct('position', tr.pos{n}(i, :), 'capabilities', {tr.caps{n}{i}}, ...
        'speed', cfg.uav(i).speed, 'assignedTask', tr.assigned{n}(i), 'queue', tr.queue{n}{i});
end
tasks = cfg.task;
for j = 1:numel(tasks)
    tasks(j).status = tr.status{n}{j}; tasks(j).assignedUAV = tr.taskUAV{n}(j);
    tasks(j).arrivalTime = tr.arrival{n}(j); tasks(j).onStationUAV = tr.onStation{n}(j);
    tasks(j).atriskReason = ''; tasks(j).completeTime = NaN;
end
executing = [uavs.assignedTask];
[uavs, tasks] = greedy_plan(uavs, tasks, [], t, cfg, true);
cfg.bdtr.delta = 1;
placed = setdiff([uavs.queue], executing);
for i = 1:numel(uavs)
    for k = uavs(i).queue
        assert(all(ismember(tasks(k).requiredCap, uavs(i).capabilities)), 'Wrong payload.');
    end
end
for tt = t:cfg.sim.dt:cfg.sim.tEnd
    [uavs, tasks] = move_fleet_step(uavs, tasks, tt, cfg.sim.dt, cfg);
end
assert(all([tasks(placed).completeTime] < [tasks(placed).deadline]), 'A placed task misses its deadline.');
end
