# STAR Runner

Robustness studies (all separate from the main results):

- [Deadline-first start](../../studies/deadline_first_start/README.md): both methods with a deadline-first starting allocation.
- [Paper attack strengths](../../studies/paper_attack_strengths/README.md): the BDTR paper's 20/30/40% strengths.
- [Do-nothing reference](../../studies/do_nothing_reference/README.md): the same cases with no reallocation.
- [Own metrics](../../studies/own_metrics/README.md): this project's own secondary scores.
- [Harmless failures](../../studies/trigger_control/README.md): how much of STAR's gain is replanning rather than recovery.
- [Held-out seeds](../../studies/heldout_seeds/README.md): 100 seeds not used in development.
- [Greedy baseline](../../GREEDY/README.md): a deadline-aware baseline. With the same scope as STAR it completes about 1 pp more tasks.
- [Periodic replanning](../../studies/periodic_replanning/README.md): replanning on a timer.

## 1. File Roles

- `V2/shared/config/experiment_config.m` — Single shared configuration (READ-ONLY).
- `V2/STAR/matlab/sim.m` — STAR simulation engine. Mirrors `V2/BDTR/matlab/sim.m` with identical physics (same `move_fleet_step`, `stretched_exec`, `overload_params`), calling `star_plan` for reallocation on payload-failure events.
- `V2/STAR/matlab/star_params.m` — Centralized default hyperparameters & ablation flags.
- `V2/STAR/matlab/star_plan.m` — Main STAR planner (Step 0 Screening, Phase A Column-Cached Cheapest-Cost Insertion, Phase B Two-Pass Cascading Relocation Chains, Phase C Lexicographic Schedule Refinement). `star_plan('__test_handles__')` is a test-only hook returning handles to the planner's own fast functions.
- Timeline primitives live inside `star_plan.m` (`refreshFast`, `screenFast`, `evalInsertFast`, `removalGainFast`, `evalIntraFast`).
- `V2/shared/metrics/classify_failures.m` — Shared BDTR and STAR classification of impossible tasks, deadline misses and unfinished tasks.
- `V2/STAR/matlab/move_fleet_step.m`, `stretched_exec.m`, `overload_params.m` — Identical copies from `V2/BDTR/matlab/`.
- `V2/STAR/matlab/compute_paper_metrics.m` — This project's older scores, still called by `sim.m`; the runners replace them (see [Metrics](#metrics)). `sim.m` separately records solver timing (`solver_ms_median`, `solver_ms_p95`, `solver_ms_total`), `screened_count`, `displaced_count`, overload activity, and failure causes.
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

### Deadline rule

In each 1 s tick, the deadline check (`t >= deadline` fails the task) runs before drones move and finish work. A task must therefore finish on a tick strictly before its deadline. Allowing a finish exactly on the deadline tick (`t > deadline`) changes Monte Carlo completion by less than 0.1 pp for either method, so the rule does not affect the comparison.

## 4. Physics Parity

- All physics (flight, overload stretch, deadline expiry, capability changes) are identical to BDTR.
- The STAR planner assumes nominal execution times and inserts the cheapest (task, UAV) pair first, accounting for deadline urgency and task migration. Phase B applies relocation chains and displacement; Phase C refines the schedule, including a queue-overload objective. Overload stretching still affects the simulated UAV execution.
- **Check A (Queue pop timing):** Confirmed: in `move_fleet_step.m`, when the executing task completes, it is removed from `uavs(i).queue` before the next task starts. The stretch factor is computed using `numel(uavs(i).queue)` which includes the executing task. For STAR's REFRESH, `Q_i` excludes the locked task.
- **Check B (Executing-task payload failure):** Confirmed: in BDTR's `sim.m`, when `PAYLOAD_FAIL` hits, the executing (`assignedTask`) task IS removed if infeasible. It is NOT protected. STAR mirrors this exactly in `starDisplaceInfeasible`.

## 5. CSV Schema

The main STAR results contain the same 36 columns as the BDTR results, followed by 5 STAR-specific columns:
`solver_ms_median`, `solver_ms_p95`, `screened_count`, `displaced_count`, `mode`.

The 36 shared columns, in order, are:

```
algorithm,scenario,experiment,strategy_label,strategy_code,strength,realised_slots,run_index,seed,instance_seed,attack_seed,timing_window_min_s,timing_window_max_s,feasibilityRate,completionRate,failedRate,unfinishedRate,reallocationCount,preemptionCount,meanCompletionTime,R_task,R_time,CRI,T_recover,T_recover_w5,T_recover_w20,nSalvaged,thetaMeanPostFail,overloadExecSteps,overloadUavSteps,overloadActivations,nCompleted,nImpossible,nDeadlineMiss,nUnfinished,completionRateFeasible
```

`timing_window_min_s` and `timing_window_max_s` record the absolute attack window in seconds (67.5 and 270). Failure causes are recorded in `nImpossible`, `nDeadlineMiss`, and `nUnfinished`. Both algorithms use `V2/shared/metrics/classify_failures.m`. An impossible task (`nImpossible`) is determined only from the scenario data: no drone that initially carries the required payload can fly directly to the task and finish it on or after its release, before its deadline, before that drone loses the payload, and by the end of the mission. The count is identical for BDTR and STAR on the same scenario. The remaining tasks that fail at their deadline are deadline misses (`nDeadlineMiss`), and the remaining tasks still open at the horizon are unfinished (`nUnfinished`). `completionRateFeasible = nCompleted / (total - nImpossible)`. Raw completion (`completionRate`) remains the main metric.

"Impossible" is an optimistic (generous) bound: it asks whether any drone carrying the required payload could finish the task if it had nothing else to do, flying straight from its t=0 position and ignoring queues and other tasks. Only clearly hopeless tasks are excluded, so the feasible denominator is as large as possible. Feasible completion therefore means completion over tasks that were not provably impossible, not completion over truly achievable tasks. This definition is identical for both algorithms, and raw completion remains the headline metric.

Ablation results append a `variant` column and do not include the three overload-logging columns.

### Metrics

- **Headline:** completion rate (`completionRate`) and deadline misses (`nDeadlineMiss`).
- **Resilience:** `R_task`, `R_time` and `CRI` are the BDTR paper's Eqs. 5, 6 and 7. Definitions, the choices the paper leaves open, and why `R_task` can exceed 1: [metrics README](../../shared/metrics/README.md).
- `T_recover` is the recovery time in Eq. 6. `T_recover_w5` and `T_recover_w20` use a 5 s and 20 s steady window instead of 10 s. `nSalvaged` is the number of tasks that lost their payload and were still completed. `thetaMeanPostFail` is the mean fleet throughput after the first failure.
- The runners record every UAV's queue length in each 1 s tick, which Eq. 6 needs, so no second run is required. `*_queue_lengths.mat` next to each CSV holds `queueLen`, with one ticks × UAVs matrix per CSV row.
- `sim.m` still returns this project's older scores under the names `R_task`, `R_time` and `CRI`. The runners replace them with the paper's values (`official_metrics.m`) before saving. The older scores are only in the [own metrics study](../../studies/own_metrics/README.md).

### Ablation statistics

`summarize_ablations.m` compares each variant with full STAR on the attack runs at 55% and 70%. The six cases with the same seed share the same tasks, so they are averaged first and the tests use 30 seed values. Wilcoxon signed-rank tests, Holm-corrected over all 8 tests. Output: `star_ablation_summary_wilcoxon.csv`.

| Removed component | Small, pp [95% CI] | Holm p | Large, pp [95% CI] | Holm p |
|---|---:|---:|---:|---:|
| A7: fleet-wide screening | −2.99 [−3.69, −2.28] | 1.7e-5 | −2.47 [−2.85, −2.10] | 1.4e-5 |
| A5: Phase C refinement | −0.67 [−1.14, −0.21] | 0.027 | −1.29 [−1.55, −1.03] | 2.3e-5 |
| A3: relocation chains | −0.17 [−0.69, +0.36] | 0.91 (not significant) | −1.00 [−1.29, −0.71] | 4.4e-5 |
| A4: priority displacement | +0.08 [−0.24, +0.39] | 0.94 (not significant) | −0.04 [−0.19, +0.10] | 0.91 (not significant) |

## 6. Zero RNG Guarantee

No `rand`, `randn`, `rng`, or any stochastic call in `sim.m`, `star_plan.m`, or any STAR function. All tie-breaks use deterministic rules: lowest task index, lowest UAV index, lowest queue position.

## 7. Failure-Cause Results

Main results (default priority start):

| Experiment | Impossible (BDTR / STAR) | Deadline misses (BDTR / STAR) | Unfinished (BDTR / STAR) | Feasible completion % (BDTR / STAR) |
|---|---:|---:|---:|---:|
| Attack Small | 264 / 264 | 7,291 / 4,934 | 0 / 0 | 65.74 / 76.75 |
| Attack Large | 462 / 462 | 10,114 / 5,241 | 0 / 0 | 68.27 / 83.43 |
| Monte Carlo Small | 26 / 26 | 7,596 / 4,477 | 0 / 0 | 68.31 / 81.31 |
| Monte Carlo Large | 1 / 1 | 10,441 / 4,054 | 0 / 0 | 71.00 / 88.74 |
