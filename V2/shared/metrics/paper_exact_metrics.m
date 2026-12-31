function [pe, qLen] = paper_exact_metrics(result, cfg)
% PAPER_EXACT_METRICS  Zeng et al. (IEEE Systems Journal, 2026) Eqs. 1-7.
%   [pe, qLen] = paper_exact_metrics(result, cfg)
%   qLen is the queue length of every UAV at every tick (uint8, ticks x UAVs).
%   result must come from a run with cfg.logTrace = true, because Eqs. 1-4 and 6
%   need the queue length of every UAV at every tick. Read-only: this function
%   does not affect any simulation decision.
%
%   Equations, as printed in the paper:
%     Eq. 1  Veff_i(t) = Vbase * eta_i(t),  Vbase = min_k 1/|Q_k(0)|
%     Eq. 2  eta_i(t)  = 1 if |Q_i(t)| <= N_Mi, else Delta
%     Eq. 3  S_i(t)    = 1 if the task is in Q_i(t), else 0
%     Eq. 4  Theta(t)  = sum_i Veff_i(t) * S_i(t)
%     Eq. 5  R_task    = (sum Omega + gamma*N_realloc) / (lambda_max*(tEnd - tStart))
%     Eq. 6  R_time    = 1 - T_recover / (tEnd - tStart)
%     Eq. 7  R_total   = alpha*R_task + (1-alpha)*R_time
%
%   The paper leaves some symbols undefined. Assumptions made here:
%     lambda_max   never defined. Set so that lambda_max*(tEnd-tStart) = number of
%                  tasks, i.e. the rate needed to finish every task. It is the same
%                  for every method on a given seed, so it only rescales R_task.
%     tStart, tEnd never defined. First payload failure and mission horizon.
%     "performance drop"  first tick at or after the first failure at which Theta
%                  is below its value on the tick before that failure.
%     "steady state"      first tick, not before the last failure, from which Theta
%                  stays constant for W seconds. W = 10 s; 5 s and 20 s also saved.
%     T_recover = 0 when Theta never drops.
%   Omega is 0/1 (no priority weights) and R_task is not capped, as printed. It can
%   exceed 1, because a salvaged task counts 1 + gamma. See README.md in this folder.

STEADY_WINDOWS_SEC = [10, 5, 20];   % first entry is the primary value
TOL = 1e-12;

assert(isfield(result, 'trace') && ~isempty(result.trace), ...
    'paper_exact_metrics:noTrace', 'Run the simulation with cfg.logTrace = true.');
tr = result.trace;
nT = numel(result.tasks);
tEnd = cfg.sim.tEnd;

% ---- Swarm throughput Theta(t), Eqs. 1-4 ----
nTicks = tr.n;
nU = numel(tr.queue{1});
qLen = zeros(nTicks, nU, 'uint8');
for k = 1:nTicks
    qLen(k, :) = cellfun(@numel, tr.queue{k});
end
vBase = 1 / max(1, double(max(qLen(1, :))));
eta = ones(nTicks, nU);
eta(qLen > cfg.bdtr.nominalCapacity) = cfg.bdtr.delta;
theta = sum(vBase * eta .* (qLen > 0), 2);
tVec = tr.t(:);

% ---- Failures ----
isDeg = strcmp({result.events.trigger}, 'degradation');
failTimes = unique([result.events(isDeg).time]);
nCompleted = sum(strcmp({result.tasks.status}, 'complete'));

pe.thetaMeanMission = mean(theta);
pe.meanExecTime = mean([result.tasks.execTime]);

if isempty(failTimes)
    pe.nSalvaged = 0;
    pe.R_task = nCompleted / nT;
    pe.R_time = 1; pe.CRI = cfg.bdtr.alpha * pe.R_task + (1 - cfg.bdtr.alpha);
    pe.T_recover = 0; pe.T_recover_w5 = 0; pe.T_recover_w20 = 0;
    pe.thetaDropped = 0; pe.tFirstFail = NaN;
    pe.thetaPreFail = NaN; pe.thetaMeanPostFail = NaN; pe.thetaAtFailures = "";
    return;
end

tFirst = failTimes(1);
tLast  = failTimes(end);
kFirst = find(tVec >= tFirst, 1);
kLast  = find(tVec >= tLast, 1);
thetaPre = theta(max(1, kFirst - 1));
kDrop = find(theta(kFirst:end) < thetaPre - TOL, 1) + kFirst - 1;

T = zeros(1, numel(STEADY_WINDOWS_SEC));
if ~isempty(kDrop)
    for w = 1:numel(STEADY_WINDOWS_SEC)
        nW = round(STEADY_WINDOWS_SEC(w) / cfg.sim.dt);
        tSteady = tEnd;
        for k = max(kDrop, kLast):(nTicks - nW)
            if max(theta(k:k + nW)) - min(theta(k:k + nW)) <= TOL
                tSteady = tVec(k);
                break;
            end
        end
        T(w) = tSteady - tVec(kDrop);
    end
end

% ---- N_realloc: tasks that lost their UAV's payload and were still completed ----
pm = compute_paper_metrics(result.tasks, result.events, cfg, tEnd);
span = tEnd - tFirst;

pe.nSalvaged  = pm.nSalvaged;
pe.R_task = (nCompleted + cfg.bdtr.gamma * pm.nSalvaged) / nT;
pe.R_time = 1 - T(1) / span;
pe.CRI    = cfg.bdtr.alpha * pe.R_task + (1 - cfg.bdtr.alpha) * pe.R_time;
pe.T_recover = T(1); pe.T_recover_w5 = T(2); pe.T_recover_w20 = T(3);
pe.thetaDropped = double(~isempty(kDrop));
pe.tFirstFail = tFirst;
pe.thetaPreFail = thetaPre;
pe.thetaMeanPostFail = mean(theta(kFirst:end));
atFail = arrayfun(@(tf) theta(find(tVec >= tf, 1)), failTimes);
pe.thetaAtFailures = strjoin(compose("%.6f", atFail(:)'), ";");
end
