# STAR Runner

Robustness study: see [Deadline-first start](../../studies/deadline_first_start/README.md), which compares the default priority start with a deadline-first start for both BDTR and STAR.

## 1. File Roles

- `V2/shared/config/experiment_config.m` — Single shared configuration (READ-ONLY).
- `V2/STAR/matlab/sim.m` — STAR simulation engine. Mirrors `V2/BDTR/matlab/sim.m` with identical physics (same `move_fleet_step`, `stretched_exec`, `overload_params`), calling `star_plan` for reallocation on payload-failure events.
- `V2/STAR/matlab/star_params.m` — Centralized default hyperparameters & ablation flags.
- `V2/STAR/matlab/star_plan.m` — Main STAR planner (Step 0 Screening, Phase A Column-Cached Cheapest-Cost Insertion, Phase B Two-Pass Cascading Relocation Chains, Phase C Lexicographic Schedule Refinement). `star_plan('__test_handles__')` is a test-only hook returning handles to the planner's own fast functions.
- `V2/STAR/matlab/star_helpers.m` — Legacy REFRESH, SCREEN, EVAL, EVAL_INTRA, REMOVAL_GAIN helpers, retained for reference. Neither the planner nor the tests call them now.
- `V2/shared/metrics/classify_failures.m` — Shared BDTR and STAR classification of impossible tasks, deadline misses and unfinished tasks.
- `V2/STAR/matlab/move_fleet_step.m`, `stretched_exec.m`, `overload_params.m` — Identical copies from `V2/BDTR/matlab/`.
- `V2/STAR/matlab/compute_paper_metrics.m` — Resilience metrics: `R_task`, `R_time`, `CRI`, `R_time_legacy`, `CRI_legacy`, `meanPostCompTime`, `throughputRecovery`, `nAtRisk`, `nSalvaged`, `T_recover`, `deltaT`. The legacy metrics use queue-based recovery. `sim.m` separately records solver timing (`solver_ms_median`, `solver_ms_p95`, `solver_ms_total`), `screened_count`, `displaced_count`, overload activity, and failure causes.
- `V2/STAR/matlab/run_star_attack.m` — 540 Attack runs, runs STAR (BDTR init + STAR recovery) only.
- `V2/STAR/matlab/run_star_mc.m` — 600 Monte Carlo runs.
- `V2/STAR/matlab/verify_star.m` — Unit verification, shared-initialization tests & smoke tests. Test 1 uses `star_plan('__test_handles__')` to check the planner's actual `refreshFast`, `screenFast`, `evalInsertFast`, `removalGainFast` and `evalIntraFast` against an independent brute-force timeline oracle.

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
- Arrivals: by default, tasks released on the same tick are assigned highest priority first with BDTR's shortest-queue rule, identically in BDTR and STAR.
- Initial allocation option: `cfg.initMode` controls the order of tasks assigned at t = 0 and when new tasks arrive, in both BDTR and STAR. `'priority'` (default, including when the field is absent) assigns highest priority first; `'deadline'` assigns earliest absolute deadline first. In both cases, ties go to the lowest task index and each task goes to the capable drone with the shortest queue. Reallocation and recovery are the same for both options.
- Overload logging: result CSVs record `overloadExecSteps`, `overloadUavSteps`, and `overloadActivations`.

## 4. Physics Parity

- All physics (flight, overload stretch, deadline expiry, capability changes) are identical to BDTR.
- The STAR planner assumes nominal execution times and inserts the cheapest (task, UAV) pair first, accounting for deadline urgency and task migration. Phase B applies relocation chains and displacement; Phase C refines the schedule, including a queue-overload objective. Overload stretching still affects the simulated UAV execution.
- **Check A (Queue pop timing):** Confirmed: in `move_fleet_step.m`, when the executing task completes, it is removed from `uavs(i).queue` before the next task starts. The stretch factor is computed using `numel(uavs(i).queue)` which includes the executing task. For STAR's REFRESH, `Q_i` excludes the locked task.
- **Check B (Executing-task payload failure):** Confirmed: in BDTR's `sim.m`, when `PAYLOAD_FAIL` hits, the executing (`assignedTask`) task IS removed if infeasible. It is NOT protected. STAR mirrors this exactly in `starDisplaceInfeasible`.

## 5. CSV Schema

The main STAR results contain the same 35 columns as the BDTR results, followed by 5 STAR-specific columns:
`solver_ms_median`, `solver_ms_p95`, `screened_count`, `displaced_count`, `mode`.

The 35 shared columns, in order, are:

```
algorithm,scenario,experiment,strategy_label,strategy_code,strength,realised_slots,run_index,seed,instance_seed,attack_seed,timing_window_min_s,timing_window_max_s,feasibilityRate,completionRate,failedRate,unfinishedRate,reallocationCount,preemptionCount,meanCompletionTime,R_task,R_time,CRI,throughputRecovery,meanPostCompTime,R_time_legacy,CRI_legacy,overloadExecSteps,overloadUavSteps,overloadActivations,nCompleted,nImpossible,nDeadlineMiss,nUnfinished,completionRateFeasible
```

`timing_window_min_s` and `timing_window_max_s` record the absolute attack window in seconds (67.5 and 270). Failure causes are recorded in `nImpossible`, `nDeadlineMiss`, and `nUnfinished`. Both algorithms use `V2/shared/metrics/classify_failures.m`. An impossible task (`nImpossible`) is determined only from the scenario data: no drone that initially carries the required payload can fly directly to the task and finish it on or after its release, before its deadline, before that drone loses the payload, and by the end of the mission. The count is identical for BDTR and STAR on the same scenario. The remaining tasks that fail at their deadline are deadline misses (`nDeadlineMiss`), and the remaining tasks still open at the horizon are unfinished (`nUnfinished`). `completionRateFeasible = nCompleted / (total - nImpossible)`. Raw completion (`completionRate`) remains the main metric.

"Impossible" is an optimistic (generous) bound: it asks whether any drone carrying the required payload could finish the task if it had nothing else to do, flying straight from its t=0 position and ignoring queues and other tasks. Only clearly hopeless tasks are excluded, so the feasible denominator is as large as possible. Feasible completion therefore means completion over tasks that were not provably impossible, not completion over truly achievable tasks. This definition is identical for both algorithms, and raw completion remains the headline metric.

Ablation results append a `variant` column and do not include the three overload-logging columns.

## 6. Zero RNG Guarantee

No `rand`, `randn`, `rng`, or any stochastic call in `sim.m`, `star_plan.m`, `star_helpers.m`, or any STAR function. All tie-breaks use deterministic rules: lowest task index, lowest UAV index, lowest queue position.

## 7. Failure-Cause Results

Main results (default priority start):

| Experiment | Impossible (BDTR / STAR) | Deadline misses (BDTR / STAR) | Unfinished (BDTR / STAR) | Feasible completion % (BDTR / STAR) |
|---|---:|---:|---:|---:|
| Attack Small | 264 / 264 | 7,291 / 4,934 | 0 / 0 | 65.74 / 76.75 |
| Attack Large | 462 / 462 | 10,114 / 5,241 | 0 / 0 | 68.27 / 83.43 |
| Monte Carlo Small | 26 / 26 | 7,596 / 4,477 | 0 / 0 | 68.31 / 81.31 |
| Monte Carlo Large | 1 / 1 | 10,441 / 4,054 | 0 / 0 | 71.00 / 88.74 |
