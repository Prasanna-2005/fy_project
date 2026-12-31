# Deadline-first start robustness study

This is a robustness study of the starting task allocation. It is not a separate strategy or reallocation method.

## What was tested

Both BDTR and STAR use a greedy rule to assign tasks at the start of the mission and when new tasks arrive: each task goes to the capable drone with the shortest queue.

- **Priority start (default):** tasks are assigned highest priority first. The BDTR paper does not state its starting rule, so this order is this project's choice.
- **Deadline-first start:** tasks are assigned by earliest absolute deadline first. This ordering is known as earliest-deadline-first (EDF).

Ties between tasks are broken by task index in both cases. The study uses the same datasets and seeds as the main experiments: Random, Balanced and Direct attacks at 40%, 55% and 70% payload loss (30 seeds each), plus 300 Monte Carlo runs (Random, 55%), for both Small and Large scenarios. That is 1,140 runs for each algorithm, 2,280 in total. Ablations were not rerun.

## Why

A reviewer questioned whether the baseline was fair. BDTR assigns tasks by priority and ignores deadlines, while STAR uses deadlines when recovering after a payload failure. Giving both algorithms the same deadline-first start tests whether STAR's advantage remains when the starting allocation also considers deadlines.

## What changed in the code

`V2/BDTR/matlab/sim.m` and `V2/STAR/matlab/sim.m` accept an optional `cfg.initMode`:

- `'priority'` (default, also used when the field is absent)
- `'deadline'` (deadline-first start)

The option affects only the assignment at t = 0 and of newly arriving tasks. The reallocation and recovery logic of both algorithms is unchanged. The main experiment runners and saved datasets use the default priority start.

## How to rerun

In MATLAB, start from the repository root and run:

```matlab
cd('V2');
addpath('studies/deadline_first_start');
run_deadline_first_start_study('all');
```

This runs all parts one after another and overwrites only this study's `results/` and `plots/`.

To run faster, open six PowerShell windows in the `V2` folder and run one of these commands in each (about 3 minutes on the development laptop):

```powershell
& "C:\Program Files\MATLAB\R2026a\bin\matlab.exe" -batch "addpath('studies/deadline_first_start'); run_deadline_first_start_study('bdtr_attack')"
& "C:\Program Files\MATLAB\R2026a\bin\matlab.exe" -batch "addpath('studies/deadline_first_start'); run_deadline_first_start_study('bdtr_mc')"
& "C:\Program Files\MATLAB\R2026a\bin\matlab.exe" -batch "addpath('studies/deadline_first_start'); run_deadline_first_start_study('star_attack_small')"
& "C:\Program Files\MATLAB\R2026a\bin\matlab.exe" -batch "addpath('studies/deadline_first_start'); run_deadline_first_start_study('star_attack_large')"
& "C:\Program Files\MATLAB\R2026a\bin\matlab.exe" -batch "addpath('studies/deadline_first_start'); run_deadline_first_start_study('star_mc_small')"
& "C:\Program Files\MATLAB\R2026a\bin\matlab.exe" -batch "addpath('studies/deadline_first_start'); run_deadline_first_start_study('star_mc_large')"
```

After all six finish, merge their results and generate the summary and plots in MATLAB, from `V2`:

```matlab
addpath('studies/deadline_first_start');
run_deadline_first_start_study('merge_and_summarize');
```

To regenerate only the summary and plots from the saved results, from the repository root:

```matlab
cd('V2');
addpath('studies/deadline_first_start');
run_deadline_first_start_study('summarize');
```

Outputs: four per-run CSVs and `summary.txt` in `results/`; two figures in `plots/`.

## Results

Completion rates are percentages. STAR margin = STAR minus BDTR, in percentage points (pp). W/T/L = runs where STAR completed more / the same number / fewer tasks than BDTR.

### Overall

| Experiment | Priority start: BDTR / STAR | Deadline-first start: BDTR / STAR | Priority margin (pp) | Deadline-first margin (pp) | Margin change (pp) | W/T/L priority | W/T/L deadline-first |
|---|---:|---:|---:|---:|---:|---:|---:|
| Attack Small (270 runs) | 65.02 / 75.94 | 66.82 / 77.17 | +10.91 | +10.34 | -0.57 | 265/1/4 | 262/3/5 |
| Attack Large (270 runs) | 67.36 / 82.40 | 69.23 / 83.93 | +15.04 | +14.69 | -0.35 | 270/0/0 | 270/0/0 |
| Monte Carlo Small (300 runs) | 68.24 ± 5.50 / 81.24 ± 7.12 | 70.08 ± 5.41 / 82.62 ± 7.50 | +13.00 | +12.54 | -0.46 | 299/0/1 | 295/1/4 |
| Monte Carlo Large (300 runs) | 70.99 ± 4.41 / 88.74 ± 5.07 | 72.68 ± 4.32 / 90.61 ± 4.79 | +17.74 | +17.93 | +0.19 | 300/0/0 | 300/0/0 |

Monte Carlo values are mean ± standard deviation.

### Attack results by case (30 paired seeds each)

| Case | Payload loss | Priority start: BDTR / STAR | Deadline-first start: BDTR / STAR | Priority margin (pp) | Deadline-first margin (pp) | Margin change (pp) | W/T/L deadline-first |
|---|---:|---:|---:|---:|---:|---:|---:|
| Small Random | 40% | 73.67 / 88.75 | 76.33 / 90.33 | +15.08 | +14.00 | -1.08 | 30/0/0 |
| Small Random | 55% | 70.25 / 84.75 | 72.08 / 86.08 | +14.50 | +14.00 | -0.50 | 30/0/0 |
| Small Random | 70% | 58.21 / 67.71 | 58.67 / 69.13 | +9.50 | +10.46 | +0.96 | 30/0/0 |
| Small Balanced | 40% | 72.92 / 87.00 | 75.42 / 88.13 | +14.08 | +12.71 | -1.37 | 29/0/1 |
| Small Balanced | 55% | 69.12 / 82.54 | 71.17 / 83.54 | +13.42 | +12.37 | -1.05 | 29/1/0 |
| Small Balanced | 70% | 57.12 / 66.87 | 58.33 / 68.29 | +9.75 | +9.96 | +0.21 | 30/0/0 |
| Small Direct | 40% | 70.75 / 79.58 | 72.67 / 80.96 | +8.83 | +8.29 | -0.54 | 29/0/1 |
| Small Direct | 55% | 59.17 / 65.71 | 61.71 / 67.33 | +6.54 | +5.62 | -0.92 | 29/0/1 |
| Small Direct | 70% | 54.00 / 60.50 | 55.04 / 60.71 | +6.50 | +5.67 | -0.83 | 26/2/2 |
| Large Random | 40% | 73.72 / 93.19 | 75.72 / 94.17 | +19.47 | +18.45 | -1.02 | 30/0/0 |
| Large Random | 55% | 71.06 / 89.53 | 72.06 / 90.31 | +18.47 | +18.25 | -0.22 | 30/0/0 |
| Large Random | 70% | 64.75 / 81.22 | 66.47 / 82.75 | +16.47 | +16.28 | -0.19 | 30/0/0 |
| Large Balanced | 40% | 74.06 / 92.11 | 75.92 / 94.08 | +18.05 | +18.16 | +0.11 | 30/0/0 |
| Large Balanced | 55% | 70.89 / 88.86 | 72.81 / 90.31 | +17.97 | +17.50 | -0.47 | 30/0/0 |
| Large Balanced | 70% | 63.53 / 80.61 | 65.39 / 81.58 | +17.08 | +16.19 | -0.89 | 30/0/0 |
| Large Direct | 40% | 68.53 / 78.58 | 70.31 / 80.17 | +10.05 | +9.86 | -0.19 | 30/0/0 |
| Large Direct | 55% | 65.50 / 76.39 | 67.61 / 77.94 | +10.89 | +10.33 | -0.56 | 30/0/0 |
| Large Direct | 70% | 54.19 / 61.08 | 56.81 / 64.03 | +6.89 | +7.22 | +0.33 | 30/0/0 |

### Failure causes

Totals across runs. Impossible tasks are determined only from the scenario data (`V2/shared/metrics/classify_failures.m`), so the count is the same for both algorithms and both starts. Feasible completion = completed / (total − impossible). No tasks were unfinished.

"Impossible" is an optimistic (generous) bound: it asks whether any drone carrying the required payload could finish the task if it had nothing else to do, flying straight from its t=0 position and ignoring queues and other tasks. Only clearly hopeless tasks are excluded, so the feasible denominator is as large as possible. Feasible completion therefore means completion over tasks that were not provably impossible, not completion over truly achievable tasks. This definition is identical for both algorithms, and raw completion remains the headline metric.

| Experiment | Impossible (both) | Priority deadline misses: BDTR / STAR | Deadline-first deadline misses: BDTR / STAR | Priority feasible completion %: BDTR / STAR | Deadline-first feasible completion %: BDTR / STAR |
|---|---:|---:|---:|---:|---:|
| Attack Small | 264 | 7,291 / 4,934 | 6,902 / 4,668 | 65.74 / 76.75 | 67.56 / 77.98 |
| Attack Large | 462 | 10,114 / 5,241 | 9,507 / 4,746 | 68.27 / 83.43 | 70.17 / 85.00 |
| Monte Carlo Small | 26 | 7,596 / 4,477 | 7,154 / 4,145 | 68.31 / 81.31 | 70.15 / 82.69 |
| Monte Carlo Large | 1 | 10,441 / 4,054 | 9,836 / 3,381 | 71.00 / 88.74 | 72.68 / 90.61 |

## Plots

![Completion with priority and deadline-first starts](plots/deadline_vs_priority_completion.png)

![Task outcomes with the deadline-first start](plots/deadline_failure_causes.png)

## Conclusion

The deadline-first start improves overall completion for both algorithms: by 1.2–1.5 pp for STAR and 1.7–1.9 pp for BDTR. STAR's overall margin stays the same within about 0.6 pp, changing by between −0.57 and +0.19 pp. STAR still wins almost every run. STAR's advantage therefore does not depend on which of these two starting orders is used. It does not show that the advantage comes from recovering lost payloads: the [harmless-failure study](../trigger_control/README.md) finds a similar margin when nothing is lost, so most of it comes from deadline-aware replanning at the failure times.

The main results continue to use the priority start.
