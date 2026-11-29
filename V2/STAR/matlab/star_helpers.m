function helpers = star_helpers()
% STAR_HELPERS  Return struct of function handles for STAR sub-routines.
%   REFRESH, SCREEN, EVAL, EVAL_INTRA, REMOVAL_GAIN, payload scarcity.
%   Aligned to move_fleet_step.m discrete-tick physics (dt = 1s default).
%   All functions are deterministic (zero RNG calls).

helpers.refresh      = @star_refresh_fn;
helpers.screen       = @star_screen_fn;
helpers.eval_insert  = @star_eval_fn;
helpers.eval_intra   = @star_eval_intra_fn;
helpers.removal_gain = @star_removal_gain_fn;
helpers.scarcity     = @compute_scarcity;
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

function [tauNom, tauStr] = discExecPair(execTime, delta, dt)
if dt > 0
    tauNom = ceil(execTime / dt) * dt;
    if delta > 0 && delta < 1
        tauStr = ceil((execTime / delta) / dt) * dt;
    else
        tauStr = tauNom;
    end
else
    tauNom = execTime;
    if delta > 0 && delta < 1
        tauStr = execTime / delta;
    else
        tauStr = execTime;
    end
end
end

%% ========================= REFRESH =========================
function info = star_refresh_fn(Q, locked, t0, pos0, taskLocs, taskExec, taskDeadlines, v, delta, nomCap, dt)
% REFRESH(i): compute completion times, slack, suffix-min F, threshold-prefix-min G, makespan.
if nargin < 11 || isempty(dt)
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
info.delta = delta;
info.dt = dt;

% Uncapped threshold indices
info.e_i = n - nomCap;
info.q_i = n + 1 - nomCap;

if delta > 0 && delta < 1
    info.rho = (1 / delta) - 1;
else
    info.rho = 0;
end

% Precompute discrete nominal/stretched execution times
[tauNomAll, tauStrAll] = discExecPair(taskExec, delta, dt);
info.tauNom = tauNomAll;
info.tauStr = tauStrAll;
info.deltaExec = tauStrAll - tauNomAll;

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
info.s     = ones(1, n);
info.execUsed = zeros(1, n);

C_prev  = t0;
prevPos = pos0;

for j = 1:n
    kj = Q(j);
    if j <= info.e_i
        if delta > 0 && delta < 1
            info.s(j) = 1 / delta;
        else
            info.s(j) = 1;
        end
        exec_j = tauStrAll(kj);
    else
        info.s(j) = 1;
        exec_j = tauNomAll(kj);
    end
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

% Threshold-prefix min G (only when q_i >= 1)
info.G = zeros(1, n);
if info.q_i >= 1 && info.q_i <= n
    info.G(info.q_i) = info.slack(info.q_i);
    for r = (info.q_i + 1):n
        info.G(r) = min(info.G(r - 1), info.slack(r));
    end
end

if n > 0
    info.T_i = info.C(n);
else
    info.T_i = t0;
end
end

%% ========================= SCREEN =========================
function [Q_new, U_scr, refreshInfo, screenLog] = star_screen_fn(Q, locked, t0, pos0, taskLocs, taskExec, taskDeadlines, v, delta, nomCap, dt)
if nargin < 11 || isempty(dt)
    dt = 1;
end
U_scr = [];
screenLog = [];

Q_new = Q;
while true
    info = star_refresh_fn(Q_new, locked, t0, pos0, taskLocs, taskExec, taskDeadlines, v, delta, nomCap, dt);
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
refreshInfo = star_refresh_fn(Q_new, locked, t0, pos0, taskLocs, taskExec, taskDeadlines, v, delta, nomCap, dt);
end

%% ========================= EVAL =========================
function [cost, margin, b_tot] = star_eval_fn(k, p, info, taskLocs, taskExec, taskDeadlines, v, opts, SP_ki, u0_k, uav_i, lambda_m_eff, capOk)
if ~capOk
    cost = Inf; margin = -Inf; b_tot = Inf;
    return;
end

Q   = info.Q;
n   = info.n;
q_i = info.q_i;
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

if opts.thresholdBlind
    exec_k = info.tauNom(k);
    delta_c = 0;
elseif q_i >= 1 && p <= q_i
    exec_k = info.tauStr(k);
    delta_c = 0;
elseif q_i >= 1 && p > q_i
    exec_k = info.tauNom(k);
    delta_c = info.deltaExec(Q(q_i));
else
    exec_k = info.tauNom(k);
    delta_c = 0;
end

b_tot = fin + fout - sh + exec_k + delta_c;
C_k   = C_prev + delta_c + fin + exec_k;

if delta_c > 0
    if info.G(p - 1) < delta_c
        cost = Inf; margin = -Inf; b_tot = Inf;
        return;
    end
end

if C_k > info.effDeadlines(k)
    cost = Inf; margin = -Inf; b_tot = Inf;
    return;
end

if info.F(p) < b_tot
    cost = Inf; margin = -Inf; b_tot = Inf;
    return;
end

if delta_c > 0
    mid_slack = info.G(p - 1) - delta_c;
else
    mid_slack = Inf;
end
margin = min([info.effDeadlines(k) - C_k, info.F(p) - b_tot, mid_slack]);

cost = b_tot * (1 + opts.mu / (margin + opts.tau_bar)) ...
     + opts.kappa_s * exec_k * SP_ki ...
     + lambda_m_eff * (uav_i ~= u0_k);
end

%% ========================= REMOVAL_GAIN =========================
function g_r = star_removal_gain_fn(r, info, taskLocs, ~, v)
Q   = info.Q;
n   = info.n;
e_i = info.e_i;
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

if e_i >= 1 && r > e_i && e_i <= n
    relief = info.deltaExec(Q(e_i));
else
    relief = 0;
end

g_r = (fin + fout - sh) + info.execUsed(r) + relief;
end

%% ========================= EVAL_INTRA =========================
function [feasible, dT] = star_eval_intra_fn(r, p, info, taskLocs, ~, taskDeadlines, v, ~, ~)
if r == p
    feasible = true; dT = 0;
    return;
end

Q   = info.Q;
n   = info.n;
e_i = info.e_i;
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
    if j <= e_i
        exec_j = info.tauStr(kj);
    else
        exec_j = info.tauNom(kj);
    end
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

%% ========================= SCARCITY =========================
function [theta, SP] = compute_scarcity(tasks, uavs, capMatrix, reqMatrix, t0_arr, tEnd, nPayloads, theta_max)
N_K = numel(tasks);
N_U = numel(uavs);

rem_mask = true(1, N_K);
for k = 1:N_K
    if strcmp(tasks(k).status, 'complete') || strcmp(tasks(k).status, 'failed')
        rem_mask(k) = false;
    end
end

T_rem = zeros(1, N_U);
for i = 1:N_U
    T_rem(i) = max(tEnd - t0_arr(i), eps);
end

theta = zeros(1, nPayloads);
for l = 1:nPayloads
    num = 0;
    for k = find(rem_mask)
        if reqMatrix(k, l)
            num = num + tasks(k).execTime;
        end
    end
    den = 0;
    for i = 1:N_U
        if capMatrix(i, l)
            den = den + T_rem(i);
        end
    end
    if den > 0
        theta(l) = num / den;
    else
        theta(l) = theta_max;
    end
end

SP = zeros(N_K, N_U);
for k = find(rem_mask)
    for i = 1:N_U
        spVal = 0;
        for l = 1:nPayloads
            if capMatrix(i, l) && ~reqMatrix(k, l)
                spVal = spVal + min(theta(l), theta_max);
            end
        end
        SP(k, i) = spVal;
    end
end
end

%% ========================= CAPABILITY CHECK =========================
function ok = is_capable(requiredCap, uavCapabilities)
ok = all(ismember(requiredCap, uavCapabilities));
end
