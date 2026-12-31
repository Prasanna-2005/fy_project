# BDTR Baseline Runner

Robustness study: see [Deadline-first start](../../studies/deadline_first_start/README.md), which compares the default priority start with a deadline-first start for both BDTR and STAR.

## 1. File Roles

- `V2/shared/config/experiment_config.m` — Single shared configuration for scenarios (`small`, `large`), attack strategies (`Random`, `Balanced`, `Direct`), interruption strengths (`[0.40, 0.55, 0.70]`), Monte Carlo settings (`Random`, `0.55`, `300` runs), seed rules, outcomes, and plot settings.
- `V2/shared/generators/common_config.m` — Scenario builder (5/10 UAVs, 80/120 tasks, `includeTravel = true` @ 5 m/s, finite deadlines).
- `V2/shared/generators/generate_attack_events.m` — Deterministic (seeded) attack event generator (`random`, `balanced`, `directed` over the absolute interval `[67.5, 270]` s (mission horizon: 680 s)).
- `V2/shared/generators/generate_datasets.m` — Generates read-only `.mat` datasets (`attack_small.mat`, `attack_large.mat`, `mc_small.mat`, `mc_large.mat`) into `V2/shared/datasets/` and verifies seeds `1:30` pairing across all 9 attack configurations.
- `V2/BDTR/matlab/sim.m` — BDTR Algorithm 1 implementation (`result = sim(cfg, 'bdtr')`), with BDTR's reallocation logic unchanged. Supports the optional `cfg.initMode` described below.
- `V2/shared/metrics/classify_failures.m` — Shared BDTR and STAR classification of impossible tasks, deadline misses and unfinished tasks.
- `V2/STAR/matlab/make_comparison_plots.m` — BDTR vs. STAR comparison plots in `V2/comparison_plots/`, including `comp3_feasible_completion` and `comp4_failure_causes`.
- `V2/BDTR/matlab/move_fleet_step.m`, `compute_paper_metrics.m`, `overload_params.m`, `stretched_exec.m` — Runtime helpers for `sim.m`.
- `V2/BDTR/matlab/run_bdtr_attack.m` — Executes the 540 Attack runs (`2` scenarios $\times$ `9` configs $\times$ `30` seeds `1:30`) and writes `V2/BDTR/results/attack/bdtr_attack_runs.csv`.
- `V2/BDTR/matlab/run_bdtr_mc.m` — Executes the 600 Monte Carlo runs (`2` scenarios $\times$ `300` seeds `1001:1300`) and writes `V2/BDTR/results/montecarlo/bdtr_mc_runs.csv`.
- `V2/shared/plotting/plot_results.m` — Algorithm-agnostic 300 dpi PNG plot generator writing Figures 1–4 to `V2/BDTR/plots/`.

## 2. How to Run

```matlab
% 1. Generate shared datasets (only if V2/shared/datasets/ is empty)
cd('V2/shared/generators');
generate_datasets;

% 2. Run BDTR experiments
cd('V2/BDTR/matlab');
run_bdtr_attack;
run_bdtr_mc;

% 3. Generate plots (PNG 300 dpi)
addpath('V2/shared/plotting');
plot_results("BDTR");
```

## 3. Decision Log

- **Physics & Travel:** Travel is always enabled (`cfg.sim.includeTravel = true`, 5 m/s) with staggered task releases and finite deadlines over a 680 s horizon: 40% of tasks are released at `t=0`, and the rest uniformly in `[0, 225]` s.
- **Changes to Copied V1 Files (no algorithm logic altered):**
  - `V2/BDTR/matlab/move_fleet_step.m`: Removed the `paper_aligned` / `includeTravel` conditional branch (original V1 lines 18–25 and lines 36–39); 5 m/s geometric travel now executes unconditionally.
  - `V2/shared/generators/common_config.m`: Added `cfg.sim.includeTravel = true;  % 5 m/s` at line 167.
  - `overload_params.m` and `stretched_exec.m` are unchanged from V1; comments in `compute_paper_metrics.m` were updated to describe the current metrics.
  - `sim.m` records failure causes through the shared `V2/shared/metrics/classify_failures.m`, records overload activity, and supports optional `cfg.initMode`; `generate_attack_events.m` uses the absolute attack window.
- **Outcomes & Labels:** Every task finishes in one of three mutually exclusive states (`completionRate + failedRate + unfinishedRate == 1`, asserted per run with tolerance `1e-9`):
  - `completionRate`: `"completed"`
  - `failedRate`: `"failed by deadline"`
  - `unfinishedRate`: `"unfinished at horizon (tEnd)"` (computed by runners from `res.tasks` because `sim.m` omits it from `result.metrics`).
- **CRI / `R_time` Queue-Pruning Note (`realistic_local`):** Under finite deadlines (travel enabled at 5 m/s), `compute_paper_metrics.m` (`detectThroughputEquilibrium`, lines 245–251) clears expired tasks (`deadline(j) <= t`) from `assigned(j)`, shrinking virtual queue lengths before the work finishes and inflating `R_time` / `CRI` when deadline misses are heavy.
- **Seed Rules:** `instanceSeed = seed`, `attackSeed = seed + 100000`. Explicit `rng(..., 'twister')` precedes every `common_config` and `generate_attack_events` call because `generate_attack_events.m` ends with `rng('shuffle')` (line 144).
- **Warning Suppression:** Runners suppress benign warnings from unmodified `sim.m:5` (`addpath('../common')`) and MATLAB's built-in `sim` shadow via `onCleanup`.
- **Plots:** 300 dpi PNG only in `V2/BDTR/plots/`:
  1. `fig1_attack_heatmap.png` — Attack matrix heatmap (`completionRate` across 3 strategies $\times$ 3 strengths).
  2. `fig2_mc_distributions.png` — Monte Carlo completion rate distributions (`Random`, strength `0.55`, $n = 300$).
  3. `fig3_mc_metrics.png` — Monte Carlo completion rate, completion over feasible tasks, and deadline-miss rate (`nDeadlineMiss` / total tasks), plus CRI as a secondary panel: mean and 95% interval for Small and Large (Random, strength 0.55).
  4. `fig4_cri_vs_attack.png` — Mean `CRI` vs. payload slots lost (`Small`: `3, 4, 6`; `Large`: `8, 10, 13`; strengths `0.40, 0.55, 0.70`) across `Random`, `Balanced`, and `Direct` with 95% $t$-interval (`df = 29`, `t = 2.04523`) and shared y-axis `[0.4, 0.8]`.
     - **Caption:** Attacks are drawn across the timing window `[67.5, 270]` s, not applied one after another in time. `'Slots lost'` is the number of failed `(UAV, payload)` slots. `CRI` is affected by the queue-pruning artifact under `realistic_local`.

## 4. Initial Allocation and Failure Causes

`cfg.initMode` controls the order of tasks assigned at t = 0 and when new tasks arrive, in both BDTR and STAR. `'priority'` (default, including when the field is absent) assigns highest priority first; `'deadline'` assigns earliest absolute deadline first. In both cases, ties go to the lowest task index and each task goes to the capable drone with the shortest queue. Reallocation and recovery are the same for both options.

Both algorithms use `V2/shared/metrics/classify_failures.m`. An impossible task (`nImpossible`) is determined only from the scenario data: no drone that initially carries the required payload can fly directly to the task and finish it on or after its release, before its deadline, before that drone loses the payload, and by the end of the mission. The count is identical for BDTR and STAR on the same scenario. The remaining tasks that fail at their deadline are deadline misses (`nDeadlineMiss`), and the remaining tasks still open at the horizon are unfinished (`nUnfinished`). `completionRateFeasible = nCompleted / (total - nImpossible)`. Raw completion (`completionRate`) remains the main metric.

"Impossible" is an optimistic (generous) bound: it asks whether any drone carrying the required payload could finish the task if it had nothing else to do, flying straight from its t=0 position and ignoring queues and other tasks. Only clearly hopeless tasks are excluded, so the feasible denominator is as large as possible. Feasible completion therefore means completion over tasks that were not provably impossible, not completion over truly achievable tasks. This definition is identical for both algorithms, and raw completion remains the headline metric.

Main results (default priority start):

| Experiment | Impossible (BDTR / STAR) | Deadline misses (BDTR / STAR) | Unfinished (BDTR / STAR) | Feasible completion % (BDTR / STAR) |
|---|---:|---:|---:|---:|
| Attack Small | 264 / 264 | 7,291 / 4,934 | 0 / 0 | 65.74 / 76.75 |
| Attack Large | 462 / 462 | 10,114 / 5,241 | 0 / 0 | 68.27 / 83.43 |
| Monte Carlo Small | 26 / 26 | 7,596 / 4,477 | 0 / 0 | 68.31 / 81.31 |
| Monte Carlo Large | 1 / 1 | 10,441 / 4,054 | 0 / 0 | 71.00 / 88.74 |
