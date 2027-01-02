function [uavs, tasks, planLog] = greedy_plan_counted(uavs, tasks, U, t, cfg, wholeFleet, order)
% GREEDY_PLAN_COUNTED  Copy of GREEDY/matlab/greedy_plan.m that counts its work.
%   Work unit = one call of finishTimes (one queue evaluation), the same unit that
%   novel_plan counts in its own workUnits. With no 7th argument the plan is exactly
%   greedy_plan's. The optional 7th argument 'order' is a permutation of the tasks to
%   place; when given, tasks are placed in that order instead of earliest deadline
%   first (used by the multi-start randomised greedy baseline).
% GREEDY_PLAN  Deadline-aware greedy insertion, earliest deadline first.
%   [uavs, tasks, planLog] = greedy_plan(uavs, tasks, U, t, cfg, wholeFleet)
%   U:          tasks without a UAV (lost their payload, or did not fit earlier)
%   wholeFleet: false = place only the tasks in U, leave all queues as they are.
%               true  = first take every waiting task out of every queue, then
%                       place all of them. Tasks being executed stay.
%
%   Rule: take tasks by earliest deadline (tie: lowest index). For each task, try
%   every position in the queue of every capable UAV. A position is allowed if the
%   task meets its deadline and no task that was on time becomes late. Use the
%   position that adds the least time (ties: earlier finish, lower UAV index, lower
%   position). If there is none, the task stays unassigned until the next plan.
%   There is no later improvement step: a placed task is never moved again.
%
%   Travel, execution and deadline rounding match the simulator's 1 s ticks, as in
%   star_plan. Overload slowdown is not predicted, also as in star_plan.

tStart = tic;
workUnits = 0;
if nargin < 7, order = []; end
dt = cfg.sim.dt;
nU = numel(uavs);
loc = vertcat(tasks.location);
execT = ceil([tasks.execTime] / dt) * dt;
lastOk = ceil([tasks.deadline] / dt) * dt - dt;   % last tick at which a finish counts
u0 = [tasks.assignedUAV];

% ---- Start point of each queue: after the task being executed, or now ----
Q = cell(1, nU); locked = zeros(1, nU); t0 = t * ones(1, nU); pos = vertcat(uavs.position);
for i = 1:nU
    q = reshape(uavs(i).queue, 1, []);
    a = uavs(i).assignedTask;
    if a > 0 && ~isempty(q) && q(1) == a && isfield(tasks, 'onStationUAV') && ...
            ~isempty(tasks(a).onStationUAV) && tasks(a).onStationUAV == i && ~isnan(tasks(a).arrivalTime)
        locked(i) = a;
        q(1) = [];
        t0(i) = max(t, tasks(a).arrivalTime + execT(a));
        pos(i, :) = tasks(a).location;
    end
    Q{i} = q;
end

if wholeFleet
    U = union(U, [Q{:}]);
    Q(:) = {zeros(1, 0)};
end

% ---- Earliest deadline first ----
U = reshape(U, 1, []);
if isempty(order)
    [~, ord] = sortrows([reshape([tasks(U).deadline], [], 1), U(:)]);
else
    order = reshape(order, 1, []);
    assert(isequal(sort(order), sort(U)), 'greedy_plan_counted:order', 'order must be a permutation of the tasks to place.');
    [~, ord] = ismember(order, U);
    ord = ord(:)';
end
for k = U(ord)
    best = [Inf, Inf]; bestI = 0; bestQ = [];
    for i = 1:nU
        if ~all(ismember(tasks(k).requiredCap, uavs(i).capabilities)), continue; end
        n = numel(Q{i});
        C0 = finishTimes(Q{i}, i);
        onTime = C0 <= lastOk(Q{i});
        endOld = max([t0(i), C0]);
        for p = 1:n + 1
            qNew = [Q{i}(1:p-1), k, Q{i}(p:end)];
            C = finishTimes(qNew, i);
            if C(p) > lastOk(k) || any(onTime(p:end) & C(p+1:end) > lastOk(Q{i}(p:end))), continue; end
            score = [C(end) - endOld, C(p)];
            if score(1) < best(1) || (score(1) == best(1) && score(2) < best(2))
                best = score; bestI = i; bestQ = qNew;
            end
        end
    end
    if bestI > 0
        Q{bestI} = bestQ;
        tasks(k).assignedUAV = bestI;
        tasks(k).status = 'assigned';
        tasks(k).atriskReason = '';
    else
        tasks(k).assignedUAV = 0;
        tasks(k).status = 'unassigned';
    end
    tasks(k).arrivalTime = NaN;
    if isfield(tasks, 'onStationUAV'), tasks(k).onStationUAV = 0; end
end

% ---- Write the queues back ----
for i = 1:nU
    if locked(i) > 0, Q{i} = [locked(i), Q{i}]; end
    uavs(i).queue = Q{i};
    if isempty(uavs(i).queue), uavs(i).assignedTask = 0; else, uavs(i).assignedTask = uavs(i).queue(1); end
end

% Tasks taken out of a queue that no longer fit anywhere
u1 = [tasks.assignedUAV];
dropped = U(u1(U) == 0 & u0(U) > 0);
planLog.elapsed_ms = toc(tStart) * 1000;
planLog.screened = struct('taskIdx', num2cell(dropped), 'fromUAV', num2cell(u0(dropped)));
planLog.screened_count = numel(dropped);
planLog.displaced_count = 0;
planLog.workUnits = workUnits;

    function C = finishTimes(q, i)
        % Finish time of each task in queue q of UAV i.
        workUnits = workUnits + 1;
        if isempty(q), C = zeros(1, 0); return; end
        pts = [pos(i, :); loc(q, :)];
        legs = ceil(sqrt(sum(diff(pts, 1, 1).^2, 2))' / (uavs(i).speed * dt)) * dt;
        if locked(i) == 0, legs(1) = max(0, legs(1) - dt); end   % moves in this tick
        C = t0(i) + cumsum(legs + execT(q));
    end
end
