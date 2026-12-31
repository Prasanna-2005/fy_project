# Metrics

**Headline metrics:** completion rate and deadline misses. A deadline miss is a task that was possible but failed at its deadline (`classify_failures.m`).

**Resilience metrics:** Eqs. 5–7 of the BDTR paper (Zeng et al.), as printed. Code: `paper_exact_metrics.m`. The runners call it through `official_metrics.m`.

| Column | Equation | Meaning |
|---|---|---|
| `R_task` | Eq. 5: (completed + 0.5 × salvaged) / (λ_max × time window) | Work done, with a bonus for tasks that lost their payload and were still completed |
| `R_time` | Eq. 6: 1 − T_recover / time window | How soon fleet throughput is steady again after the first drop |
| `CRI` | Eq. 7: 0.5 × R_task + 0.5 × R_time | Combined score |

Eq. 6 needs every UAV's queue length in every 1 s tick. The main runners record this during the run (`cfg.logTrace = true`, which does not change any decision) and save it as `*_queue_lengths.mat` beside each results CSV.

## What the paper leaves open, and what we chose

The same choices apply to every method.

- **λ_max × time window** is not defined. We use the number of tasks, i.e. the rate needed to finish everything. This only rescales `R_task`.
- **Start and end of the window** are not defined. We use the first payload failure and the mission end (680 s).
- **"Steady" throughput** is not defined. We use no change for 10 s, starting no earlier than the last failure. `T_recover_w5` and `T_recover_w20` give 5 s and 20 s.

## When R_task is above 1

Eq. 5 is not limited to 1. A salvaged task counts 1.5: once as completed and 0.5 as the bonus. If nearly all tasks are completed and many were salvaged, the total passes the number of tasks.

We keep the value as the equation gives it. We do not cap it, because a cap would change the paper's equation and hide differences between good runs. Read `R_task` as a score, not a percentage.

Runs above 1:

| Data | BDTR | STAR |
|---|---:|---:|
| Monte Carlo Small | 0 of 300 | 24 of 300 |
| Monte Carlo Large | 0 of 300 | 99 of 300 |
| Attack Small | 0 of 270 | 15 of 270 |
| Attack Large | 0 of 270 | 55 of 270 |

Deadlines and travel do not cause this. They lower `R_task`, because the equation has no term for them: a task that arrives late or is too far away simply counts as not completed. This is why `R_task` is reported next to raw completion and deadline misses, not instead of them.

## Results

Means. The difference is STAR − BDTR with a paired 95% CI. Attack runs are first averaged over the 9 cases of each seed, so n = 30 there and n = 300 for Monte Carlo. Wilcoxon p-values are Holm-corrected over all 20 tests.

| Data | Metric | BDTR | STAR | Difference [95% CI] | dz | Holm p |
|---|---|---:|---:|---:|---:|---:|
| Monte Carlo Small | Completion | 0.682 | 0.812 | +0.130 [0.125, 0.135] | 3.09 | 9.7e-50 |
| | Deadline misses per run | 25.32 | 14.92 | −10.40 [−10.78, −10.01] | −3.09 | 9.7e-50 |
| | R_task | 0.728 | 0.893 | +0.166 [0.160, 0.172] | 3.08 | 9.7e-50 |
| | R_time | 0.869 | 0.873 | +0.004 [0.002, 0.007] | 0.18 | 2.6e-4 |
| | CRI | 0.798 | 0.883 | +0.085 [0.082, 0.088] | 2.85 | 9.7e-50 |
| Monte Carlo Large | Completion | 0.710 | 0.887 | +0.177 [0.173, 0.182] | 4.40 | 9.7e-50 |
| | Deadline misses per run | 34.80 | 13.51 | −21.29 [−21.84, −20.74] | −4.40 | 9.7e-50 |
| | R_task | 0.757 | 0.974 | +0.218 [0.212, 0.224] | 4.15 | 9.7e-50 |
| | R_time | 0.801 | 0.786 | **−0.015** [−0.019, −0.010] | −0.38 | 4.5e-11 |
| | CRI | 0.779 | 0.880 | +0.101 [0.097, 0.105] | 2.91 | 1.1e-49 |
| Attack Small | Completion | 0.650 | 0.759 | +0.109 [0.102, 0.116] | 5.63 | 2.0e-5 |
| | Deadline misses per run | 27.00 | 18.27 | −8.73 [−9.31, −8.15] | −5.63 | 2.0e-5 |
| | R_task | 0.689 | 0.827 | +0.138 [0.129, 0.148] | 5.61 | 2.0e-5 |
| | R_time | 0.869 | 0.868 | −0.001 [−0.006, 0.003] | −0.12 | 0.85 |
| | CRI | 0.779 | 0.847 | +0.068 [0.063, 0.074] | 4.53 | 2.0e-5 |
| Attack Large | Completion | 0.674 | 0.824 | +0.150 [0.144, 0.157] | 9.25 | 2.0e-5 |
| | Deadline misses per run | 37.46 | 19.41 | −18.05 [−18.78, −17.32] | −9.25 | 2.0e-5 |
| | R_task | 0.707 | 0.889 | +0.182 [0.175, 0.190] | 9.02 | 2.0e-5 |
| | R_time | 0.794 | 0.778 | **−0.017** [−0.024, −0.009] | −0.79 | 2.0e-4 |
| | CRI | 0.751 | 0.834 | +0.083 [0.077, 0.089] | 5.25 | 2.0e-5 |

STAR is better on completion, deadline misses, R_task and CRI everywhere. On R_time it is slightly **worse** in Large, about equal in Attack Small and only just better in Monte Carlo Small.

Tables: `V2/comparison_tables/official_metrics_summary.csv` and `r_task_above_1.csv`, written by `V2/studies/review_stats/analyse.py`.

## Limits of Eqs. 5–7 in this setup

- The paper's throughput depends on which UAVs have tasks queued. It falls when a UAV finishes early or when tasks expire, so a lower value does not always mean worse performance.
- With several failures, recovery cannot end before the last failure for any method. `R_time` then mostly shows when the failures happened.
- The per-UAV resilience in the paper's Figs. 9–10 has no formula, so it is not computed.

This project's own earlier scores are kept in [`V2/studies/own_metrics`](../../studies/own_metrics/README.md).
