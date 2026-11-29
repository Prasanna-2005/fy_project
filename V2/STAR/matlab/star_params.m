function sp = star_params(overrides)
% STAR_PARAMS  Centralized default hyperparameters & ablation flags for STAR.
%
%   sp = star_params()           returns all defaults
%   sp = star_params(overrides)  merges struct 'overrides' on top of defaults

sp = struct();

% ---- Hyperparameters (fixed across all seeds) ----
sp.mu       = 1.0;    % slack urgency multiplier
sp.nu       = 50.0;   % deadline-margin urgency weight in Phase A
sp.kappa_s  = 0.25;   % payload scarcity weight
sp.theta_max = 5.0;   % scarcity cap
sp.lambda_m = 2.0;    % migration penalty
sp.tau_bar  = 20.0;   % nominal mean execution time (seconds)
sp.eps_tol  = 1e-6;   % lexicographic improvement tolerance
sp.B        = 3;      % max relocation candidates per UAV in Phase B
sp.D_max    = 2;      % max relocation chain depth in Phase B
sp.W        = 4;      % intra-queue resequencing half-window in Phase C
sp.m_max    = 3;      % max refinement moves per task; loop cap = m_max * N_K

% ---- Mode & Ablation Flags ----
sp.initMode       = 'star';    % 'star' (STAR-Full) or 'bdtr' (STAR-Realloc)
sp.reallocMode    = 'star';    % 'star' or 'bdtr'
sp.screenScope    = 'all';     % 'all' or 'affected'
sp.allowDisplace  = true;      % Phase B Pass 2
sp.enableRefine   = true;      % Phase C
sp.thresholdBlind = false;     % Ablation A1: s_k=1, delta_c=0
sp.useOppCost     = true;      % Ablation A2: false => cheapest-cost ordering
sp.traceRefine    = false;     % Optional: record Lambda trace in Phase C

% ---- Override merging ----
if nargin >= 1 && isstruct(overrides)
    fns = fieldnames(overrides);
    for f = 1:numel(fns)
        sp.(fns{f}) = overrides.(fns{f});
    end
end
end
