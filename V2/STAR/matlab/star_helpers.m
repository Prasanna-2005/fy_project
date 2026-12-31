function helpers = star_helpers()
% STAR_HELPERS  Return struct of function handles for STAR sub-routines.
%   REFRESH, SCREEN, EVAL, EVAL_INTRA, REMOVAL_GAIN.
%   Aligned to move_fleet_step.m discrete-tick physics (dt = 1s default).
%   All functions are deterministic (zero RNG calls).
%   Legacy reference implementation, no longer called by star_plan or verify_star.
%   star_plan uses its own fast functions; verify_star Test 1 accesses those
%   through star_plan('__test_handles__').

helpers.refresh      = @star_refresh_fn;
helpers.screen       = @star_screen_fn;
helpers.eval_insert  = @star_eval_fn;
helpers.eval_intra   = @star_eval_intra_fn;
helpers.removal_gain = @star_removal_gain_fn;
helpers.is_capable   = @is_capable;
end

%% ========================= DISCRETE HELPERS =========================
function tt = discTravelTask(p1, p2, v, dt)
d = norm(p1 - p2);
if dt > 0
    tt = ceil(d / (v * dt)) * dt;
else
    tt = d / v;
end
end

function tt = discTravelAnchor(pos0, p1, locked, v, dt)
d = norm(pos0 - p1);
if dt > 0
    if locked > 0
        tt = ceil(d / (v * dt)) * dt;
    else
        if d > 1e-6
            tt = max(0, ceil(d / (v * dt)) - 1) * dt;
        else
            tt = 0;
        end
    end
else
    tt = d / v;
end
end

function tauNom = discExecNominal(execTime, dt)
if dt > 0
    tauNom = ceil(execTime / dt) * dt;
else
    tauNom = execTime;
end
end

%% ========================= REFRESH =========================
function info = star_refresh_fn(Q, locked, t0, pos0, taskLocs, taskExec, taskDeadlines, v, dt)
% REFRESH(i): compute completion times, slack, suffix-min F, makespan.
if nargin < 9 || isempty(dt)
    dt = 1;
end

n = numel(Q);
c_i = (locked > 0);

info.n   = n;
info.c_i = c_i;
info.Q   = Q;
info.locked = locked;
info.t0  = t0;
info.pos0 = pos0;
info.dt = dt;

% Precompute discrete nominal execution times
tauNomAll = discExecNominal(taskExec, dt);
info.tauNom = tauNomAll;

% Effective discrete deadline (sim.m checks t >= deadline before move_fleet_step)
if dt > 0
    effDeadlines = ceil(taskDeadlines / dt) * dt - dt;
    effDeadlines(isinf(taskDeadlines)) = Inf;
else
    effDeadlines = taskDeadlines;
end
info.effDeadlines = effDeadlines;

% Forward pass
info.C     = zeros(1, n);
info.slack = zeros(1, n);
info.execUsed = zeros(1, n);

C_prev  = t0;
prevPos = pos0;

for j = 1:n
    kj = Q(j);
    exec_j = tauNomAll(kj);
    info.execUsed(j) = exec_j;
    if j == 1
        travelTime = discTravelAnchor(pos0, taskLocs(kj, :), locked, v, dt);
    else
        travelTime = discTravelTask(prevPos, taskLocs(kj, :), v, dt);
    end
    info.C(j) = C_prev + travelTime + exec_j;
    info.slack(j) = effDeadlines(kj) - info.C(j);
    C_prev = info.C(j);
    prevPos = taskLocs(kj, :);
end

% Suffix min F (length n+1, F(n+1) = +Inf)
info.F = zeros(1, n + 1);
info.F(n + 1) = Inf;
for j = n:-1:1
    info.F(j) = min(info.F(j + 1), info.slack(j));
end

if n > 0
    info.T_i = info.C(n);
else
    info.T_i = t0;
end
end

%% ========================= SCREEN =========================
function [Q_new, U_scr, refreshInfo, screenLog] = star_screen_fn(Q, locked, t0, pos0, taskLocs, taskExec, taskDeadlines, v, dt)
if nargin < 9 || isempty(dt)
    dt = 1;
end
U_scr = [];
screenLog = [];

Q_new = Q;
while true
    info = star_refresh_fn(Q_new, locked, t0, pos0, taskLocs, taskExec, taskDeadlines, v, dt);
    n = info.n;
    found = false;
    for j = n:-1:1
        if info.slack(j) < 0
            removedTask = Q_new(j);
            removedSlack = info.slack(j);
            U_scr(end+1) = removedTask; %#ok<AGROW>
            screenLog = [screenLog; struct('taskIdx', removedTask, 'slackValue', removedSlack)]; %#ok<AGROW>
            Q_new(j) = [];
            found = true;
            break;
        end
    end
    if ~found
        break;
    end
end
refreshInfo = star_refresh_fn(Q_new, locked, t0, pos0, taskLocs, taskExec, taskDeadlines, v, dt);
end

%% ========================= EVAL =========================
function [cost, margin, b_tot] = star_eval_fn(k, p, info, taskLocs, taskExec, taskDeadlines, v, opts, u0_k, uav_i, lambda_m_eff, capOk)
if ~capOk
    cost = Inf; margin = -Inf; b_tot = Inf;
    return;
end

Q   = info.Q;
n   = info.n;
dt  = info.dt;

if p == 1
    C_prev = info.t0;
    fin = discTravelAnchor(info.pos0, taskLocs(k, :), info.locked, v, dt);
    if n >= 1
        fout = discTravelTask(taskLocs(k, :), taskLocs(Q(1), :), v, dt);
        sh   = discTravelAnchor(info.pos0, taskLocs(Q(1), :), info.locked, v, dt);
    else
        fout = 0;
        sh   = 0;
    end
else
    prevPos = taskLocs(Q(p - 1), :);
    C_prev  = info.C(p - 1);
    fin     = discTravelTask(prevPos, taskLocs(k, :), v, dt);
    if p <= n
        fout = discTravelTask(taskLocs(k, :), taskLocs(Q(p), :), v, dt);
        sh   = discTravelTask(prevPos, taskLocs(Q(p), :), v, dt);
    else
        fout = 0;
        sh   = 0;
    end
end

exec_k = info.tauNom(k);
b_tot = fin + fout - sh + exec_k;
C_k   = C_prev + fin + exec_k;

if C_k > info.effDeadlines(k)
    cost = Inf; margin = -Inf; b_tot = Inf;
    return;
end

if info.F(p) < b_tot
    cost = Inf; margin = -Inf; b_tot = Inf;
    return;
end

margin = min([info.effDeadlines(k) - C_k, info.F(p) - b_tot]);

cost = b_tot * (1 + opts.mu / (margin + opts.tau_bar)) ...
     + lambda_m_eff * (uav_i ~= u0_k);
end

%% ========================= REMOVAL_GAIN =========================
function g_r = star_removal_gain_fn(r, info, taskLocs, ~, v)
Q   = info.Q;
n   = info.n;
dt  = info.dt;
k_r = Q(r);

if r == 1
    fin = discTravelAnchor(info.pos0, taskLocs(k_r, :), info.locked, v, dt);
    if n > 1
        fout = discTravelTask(taskLocs(k_r, :), taskLocs(Q(2), :), v, dt);
        sh   = discTravelAnchor(info.pos0, taskLocs(Q(2), :), info.locked, v, dt);
    else
        fout = 0;
        sh   = 0;
    end
else
    prevPos = taskLocs(Q(r - 1), :);
    fin = discTravelTask(prevPos, taskLocs(k_r, :), v, dt);
    if r < n
        fout = discTravelTask(taskLocs(k_r, :), taskLocs(Q(r + 1), :), v, dt);
        sh   = discTravelTask(prevPos, taskLocs(Q(r + 1), :), v, dt);
    else
        fout = 0;
        sh   = 0;
    end
end

g_r = (fin + fout - sh) + info.execUsed(r);
end

%% ========================= EVAL_INTRA =========================
function [feasible, dT] = star_eval_intra_fn(r, p, info, taskLocs, ~, taskDeadlines, v, ~, ~)
if r == p
    feasible = true; dT = 0;
    return;
end

Q   = info.Q;
n   = info.n;
dt  = info.dt;

a = min(r, p);
b = max(r, p);

if p < r
    Q_sub = [Q(r), Q(p:(r-1))];
else
    Q_sub = [Q((r+1):p), Q(r)];
end

if a == 1
    C_curr = info.t0;
else
    C_curr = info.C(a - 1);
end

feasible = true;
for jj = 1:(b - a + 1)
    j = a + jj - 1;
    kj = Q_sub(jj);
    exec_j = info.tauNom(kj);
    if jj == 1
        if a == 1
            travelTime = discTravelAnchor(info.pos0, taskLocs(kj, :), info.locked, v, dt);
        else
            travelTime = discTravelTask(taskLocs(Q(a - 1), :), taskLocs(kj, :), v, dt);
        end
    else
        travelTime = discTravelTask(taskLocs(Q_sub(jj - 1), :), taskLocs(kj, :), v, dt);
    end
    C_curr = C_curr + travelTime + exec_j;
    if C_curr > info.effDeadlines(kj)
        feasible = false;
        dT = Inf;
        return;
    end
end

last_kj = Q_sub(end);
if b < n
    newArrival  = C_curr + discTravelTask(taskLocs(last_kj, :), taskLocs(Q(b + 1), :), v, dt);
    origArrival = info.C(b) + discTravelTask(taskLocs(Q(b), :), taskLocs(Q(b + 1), :), v, dt);
    dT = newArrival - origArrival;
else
    dT = C_curr - info.C(n);
end

if info.F(b + 1) < dT
    feasible = false;
    dT = Inf;
    return;
end
end

function ok = is_capable(requiredCap, uavCapabilities)
ok = all(ismember(requiredCap, uavCapabilities));
end
