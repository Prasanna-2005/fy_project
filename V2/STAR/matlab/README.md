# STAR Runner

## 1. File Roles

- `V2/shared/config/experiment_config.m` — Single shared configuration (READ-ONLY).
- `V2/STAR/matlab/sim.m` — STAR simulation engine. Mirrors `V2/BDTR/matlab/sim.m` with identical physics (same `move_fleet_step`, `stretched_exec`, `overload_params`), calling `star_plan` for allocation/reallocation.
- `V2/STAR/matlab/star_params.m` — Centralized default hyperparameters & ablation flags.
- `V2/STAR/matlab/star_plan.m` — Main STAR planner (Step 0 Screening, Phase A Column-Cached Opportunity-Cost Insertion, Phase B Two-Pass Cascading Relocation Chains, Phase C Lexicographic Schedule Refinement).
- `V2/STAR/matlab/star_helpers.m` — REFRESH, SCREEN, EVAL, EVAL_INTRA, REMOVAL_GAIN, payload scarcity helpers.
- `V2/STAR/matlab/move_fleet_step.m`, `stretched_exec.m`, `overload_params.m` — Identical copies from `V2/BDTR/matlab/`.
- `V2/STAR/matlab/compute_paper_metrics.m` — Extended metrics: `R_time_strict`, `CRI_strict`, `R_time_default`, `CRI_default`, solver timing.
- `V2/STAR/matlab/run_star_attack.m` — 540 Attack runs, supports `'star-full'` and `'star-realloc'` modes.
- `V2/STAR/matlab/run_star_mc.m` — 600 Monte Carlo runs.
- `V2/STAR/matlab/verify_star.m` — Unit verification & single-seed smoke tests.

## 2. How to Run

```matlab
% 1. Verify (unit tests + single-seed smoke tests only)
cd('V2/STAR/matlab');
verify_star;

% 2. Full runs (DO NOT run until verify_star passes and you have approval)
run_star_attack('star-full');
run_star_attack('star-realloc');
run_star_mc('star-full');
run_star_mc('star-realloc');

% 3. Generate plots
addpath('V2/shared/plotting');
plot_results("STAR");
```

## 3. Modes

- **STAR-Full** (`'star-full'`): Uses `star_plan` at `t=0` and for all reallocation.
- **STAR-Realloc** (`'star-realloc'`): Uses BDTR's exact `t=0` greedy allocation; `star_plan` only for reallocation on `PAYLOAD_FAIL` events.

## 4. Physics Parity

- All physics (flight, overload stretch, deadline expiry, capability changes) are identical to BDTR.
- **Check A (Queue pop timing):** Confirmed: in `move_fleet_step.m`, when the executing task completes, it is removed from `uavs(i).queue` before the next task starts. The stretch factor is computed using `numel(uavs(i).queue)` which includes the executing task. For STAR's REFRESH, `Q_i` excludes the locked task, and `e_i = n - N_M` matches the queue count behavior (since `n + c_i` = total queue count).
- **Check B (Executing-task payload failure):** Confirmed: in BDTR's `sim.m`, when `PAYLOAD_FAIL` hits, the executing (`assignedTask`) task IS removed if infeasible. It is NOT protected. STAR mirrors this exactly in `starDisplaceInfeasible`.

## 5. CSV Schema

Identical first 24 columns as BDTR, plus 9 STAR-specific columns appended:
`CRI_strict`, `R_time_strict`, `CRI_default`, `R_time_default`, `solver_ms_median`, `solver_ms_p95`, `screened_count`, `displaced_count`, `mode`.

## 6. Zero RNG Guarantee

No `rand`, `randn`, `rng`, or any stochastic call in `sim.m`, `star_plan.m`, `star_helpers.m`, or any STAR function. All tie-breaks use deterministic rules: lowest task index, lowest UAV index, lowest queue position.
