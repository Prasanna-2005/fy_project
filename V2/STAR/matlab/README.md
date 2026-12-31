# STAR Runner

## 1. File Roles

- `V2/shared/config/experiment_config.m` — Single shared configuration (READ-ONLY).
- `V2/STAR/matlab/sim.m` — STAR simulation engine. Mirrors `V2/BDTR/matlab/sim.m` with identical physics (same `move_fleet_step`, `stretched_exec`, `overload_params`), calling `star_plan` for reallocation on payload-failure events.
- `V2/STAR/matlab/star_params.m` — Centralized default hyperparameters & ablation flags.
- `V2/STAR/matlab/star_plan.m` — Main STAR planner (Step 0 Screening, Phase A Column-Cached Cheapest-Cost Insertion, Phase B Two-Pass Cascading Relocation Chains, Phase C Lexicographic Schedule Refinement).
- `V2/STAR/matlab/star_helpers.m` — REFRESH, SCREEN, EVAL, EVAL_INTRA, REMOVAL_GAIN helpers.
- `V2/STAR/matlab/move_fleet_step.m`, `stretched_exec.m`, `overload_params.m` — Identical copies from `V2/BDTR/matlab/`.
- `V2/STAR/matlab/compute_paper_metrics.m` — Extended metrics: `R_time_strict`, `CRI_strict`, `R_time_default`, `CRI_default`, solver timing.
- `V2/STAR/matlab/run_star_attack.m` — 540 Attack runs, runs STAR (BDTR init + STAR recovery) only.
- `V2/STAR/matlab/run_star_mc.m` — 600 Monte Carlo runs.
- `V2/STAR/matlab/verify_star.m` — Unit verification, shared-initialization tests & smoke tests.

## 2. How to Run

```matlab
% 1. Verify (unit tests + single-seed smoke tests only)
cd('V2/STAR/matlab');
verify_star;

% 2. Full runs (DO NOT run until verify_star passes and you have approval)
run_star_attack;   % STAR = BDTR init + STAR recovery
run_star_mc;

% 3. Generate plots
addpath('V2/shared/plotting');
plot_results("STAR");
```

## 3. Modes

- **STAR** (`'star-realloc'`, the only mode): Uses BDTR's exact greedy allocation at `t=0` and for newly released tasks; `star_plan` runs only for reallocation on `PAYLOAD_FAIL` events.

### Experiment and allocation rules

- Deadlines: the estimated queue slot is randomly permuted across tasks (same multiset), removing the task-index dependence; formula unchanged.
- Releases: 40% of tasks (random subset) released at `t=0`; the rest uniformly in `[0, 225]` s. Deadline = release + relative deadline. The mission horizon is 680 s, and payload failures occur in `[67.5, 270]` s. Parameters in `experiment_config.m` (`cfg.release`).
- Arrivals: tasks released on the same tick are assigned highest priority first with BDTR's shortest-queue rule, identically in BDTR and STAR.
- Overload logging: result CSVs record `overloadExecSteps`, `overloadUavSteps`, and `overloadActivations`.

## 4. Physics Parity

- All physics (flight, overload stretch, deadline expiry, capability changes) are identical to BDTR.
- The STAR planner assumes nominal execution times and inserts the cheapest (task, UAV) pair first, accounting for deadline urgency and task migration. Phase B applies relocation chains and displacement; Phase C refines the schedule, including a queue-overload objective. Overload stretching still affects the simulated UAV execution.
- **Check A (Queue pop timing):** Confirmed: in `move_fleet_step.m`, when the executing task completes, it is removed from `uavs(i).queue` before the next task starts. The stretch factor is computed using `numel(uavs(i).queue)` which includes the executing task. For STAR's REFRESH, `Q_i` excludes the locked task.
- **Check B (Executing-task payload failure):** Confirmed: in BDTR's `sim.m`, when `PAYLOAD_FAIL` hits, the executing (`assignedTask`) task IS removed if infeasible. It is NOT protected. STAR mirrors this exactly in `starDisplaceInfeasible`.

## 5. CSV Schema

The main STAR results contain the same 35 columns as the BDTR results, followed by 5 STAR-specific columns:
`solver_ms_median`, `solver_ms_p95`, `screened_count`, `displaced_count`, `mode`.

`timing_window_min_s` and `timing_window_max_s` record the absolute attack window in seconds (67.5 and 270). Failure causes are recorded in `nImpossible`, `nDeadlineMiss`, and `nUnfinished`; `completionRateFeasible` is completed tasks divided by tasks that are not impossible. Ablation results append a `variant` column and do not include the three overload-logging columns.

## 6. Zero RNG Guarantee

No `rand`, `randn`, `rng`, or any stochastic call in `sim.m`, `star_plan.m`, `star_helpers.m`, or any STAR function. All tie-breaks use deterministic rules: lowest task index, lowest UAV index, lowest queue position.
