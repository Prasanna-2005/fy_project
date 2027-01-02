function p = novel_params(overrides)
% NOVEL_PARAMS  Parameters and ablation switches for the NOVEL planner.
%   p = novel_params()            defaults
%   p = novel_params(overrides)   defaults with fields of struct overrides replaced
%
% Component switches (set to false for ablations):
%   useRegret     (unused: the separate regret step was removed as a no-op)
%   regretK       2 = regret-2 insertion inside dropping and LNS; 1 = cheapest insertion
%   useDrop       exhaustive remove-one-and-reinsert (ejection move) (with re-insertion elsewhere)
%   useScarcity   scarce-payload protection (penalty in the insertion cost)
%   useLNS        ruin-and-recreate search within the time budget
% With every switch false, novel_plan returns exactly the whole-fleet greedy plan.

p = struct();

% ---- Component switches ----
p.useRegret   = true;   % unused / deprecated: kept so old ablation structs still load
p.useDrop     = true;
p.useScarcity = true;
p.useLNS      = true;

% ---- Start plan ----
% true: start from GREEDY/matlab/greedy_plan.m (whole-fleet mode), unchanged.
p.startFromGreedy = true;

% ---- Regret insertion ----
p.regretK = 2;              % regret-k (2 = second best minus best; 1 = cheapest insertion)

% ---- Dropping ----
p.dropMaxPasses = 30;       % safety cap on drop iterations per plan
p.dropOrder     = 'queue';    % order of drop candidates: 'queue', 'slack', 'long', 'late'
p.dropBudgetMs  = 0;        % work budget for the dropping step (ms, x workPerMs); 0 = no limit (tuning: a 40 limit cost ~0.4 pp)

% ---- Scarce-payload protection ----
% penalty (seconds) = scarcityWeight * max(0, scarcity(i) - bestScarcity(k))
%   scarcity(i)     = pending demand for the payload types UAV i still carries
%                     divided by the number of working payload slots it carries
%   bestScarcity(k) = smallest scarcity among UAVs that can do task k
% So a drone whose payloads are in higher demand than necessary for task k is
% charged, and a drone that is the only kind able to do k is never charged.
p.scarcityWeight = 20;

% ---- Queue capacity ----
% nominalCapacity (16 Small, 12 Large) is a SOFT limit in this simulator: a longer
% queue is allowed but its active task is slowed by 1/delta (stretched_exec).
% 'soft' = allowed, but each task above the limit adds capacityPenalty seconds
%          to the insertion cost (overload is not in the time model, as in greedy)
% 'hard' = a queue may not grow beyond the limit (a queue already above it may
%          not grow further)
% 'off'  = ignore capacity
p.capacityMode    = 'soft';
p.capacityPenalty = 10;

% ---- Ruin-and-recreate (LNS) ----
p.timeBudgetMs   = 50;      % budget per plan for the LNS (ms), see budgetMode
% 'work' (default): deterministic budget. The LNS stops after
%   timeBudgetMs * workPerMs queue evaluations, so the same seed always gives
%   the same plan (a wall-clock limit depends on machine load and JIT warm-up).
%   workPerMs = how many queue evaluations fit in 1 ms (calibrate on the laptop).
% 'time': wall-clock limit of timeBudgetMs (not bit-reproducible).
p.budgetMode     = 'work';
p.workPerMs      = 40;
p.lnsMaxIter     = 100000;  % safety cap on iterations
p.lnsRemoveMin   = 2;       % k drawn uniformly in [lnsRemoveMin, lnsRemoveMax]
p.lnsRemoveMax   = 6;
p.lnsOperators   = {'random', 'related', 'worst'};
p.relatedDistW   = 1.0;     % related removal: weight of travel time between tasks (s)
p.relatedDeadW   = 0.25;    % related removal: weight of deadline difference (s)
p.relatedCapBonus = 30;     % related removal: bonus (s) for needing the same payload

% ---- Determinism ----
% The LNS seeds the RNG from cfg.novelSeed (set by run_novel to the run seed)
% and the plan time t, and restores the previous RNG state afterwards.
p.slackTieBreak = true;     % accept equal on-time count with more total slack
p.seed = [];                % optional fixed seed; overrides cfg.novelSeed

if nargin >= 1 && ~isempty(overrides)
    fns = fieldnames(overrides);
    for f = 1:numel(fns)
        p.(fns{f}) = overrides.(fns{f});
    end
end
end
