# The BDTR paper's own metrics (Eqs. 1–7)

The main CSVs contain `R_task`, `R_time` and `CRI`, but those are this project's own versions. This study computes the paper's equations as printed, for BDTR, STAR and a do-nothing reference. Code: `V2/shared/metrics/paper_exact_metrics.m`.

The runs had to be repeated because the paper's `R_time` needs every UAV's queue length at every second, which the main CSVs do not store. All 2,280 BDTR and STAR reruns match the main CSVs (solver times excluded).

## Results

Means. The difference is STAR − BDTR with a paired 95% CI. Attack runs are first averaged over the 9 cases of each seed, so n = 30 there and n = 300 for Monte Carlo. Holm p covers the 20 different tests.

| Data | Metric | BDTR | STAR | Difference [95% CI] | dz | Holm p |
|---|---|---:|---:|---:|---:|---:|
| Monte Carlo Small | Raw completion | 0.682 | 0.812 | +0.130 [0.125, 0.135] | 3.09 | 9.7e-50 |
| | Eq. 5 R_task | 0.728 | 0.893 | +0.166 [0.160, 0.172] | 3.08 | 1.1e-49 |
| | Eq. 6 R_time | 0.869 | 0.873 | +0.004 [0.002, 0.007] | 0.18 | 3.8e-4 |
| | Eq. 7 CRI | 0.798 | 0.883 | +0.085 [0.082, 0.088] | 2.85 | 1.1e-49 |
| Monte Carlo Large | Raw completion | 0.710 | 0.887 | +0.177 [0.173, 0.182] | 4.40 | 1.0e-49 |
| | Eq. 5 R_task | 0.757 | 0.974 | +0.218 [0.212, 0.224] | 4.15 | 1.1e-49 |
| | Eq. 6 R_time | 0.801 | 0.786 | **−0.015** [−0.019, −0.010] | −0.38 | 4.5e-11 |
| | Eq. 7 CRI | 0.779 | 0.880 | +0.101 [0.097, 0.105] | 2.91 | 1.3e-49 |
| Attack Small | Raw completion | 0.650 | 0.759 | +0.109 [0.102, 0.116] | 5.63 | 2.0e-5 |
| | Eq. 5 R_task | 0.689 | 0.827 | +0.138 [0.129, 0.148] | 5.61 | 2.0e-5 |
| | Eq. 6 R_time | 0.869 | 0.868 | −0.001 [−0.006, 0.003] | −0.12 | 0.85 |
| | Eq. 7 CRI | 0.779 | 0.847 | +0.068 [0.063, 0.074] | 4.53 | 2.0e-5 |
| Attack Large | Raw completion | 0.674 | 0.824 | +0.150 [0.144, 0.157] | 9.25 | 2.0e-5 |
| | Eq. 5 R_task | 0.707 | 0.889 | +0.182 [0.175, 0.190] | 9.02 | 2.0e-5 |
| | Eq. 6 R_time | 0.794 | 0.778 | **−0.017** [−0.024, −0.009] | −0.79 | 2.6e-4 |
| | Eq. 7 CRI | 0.751 | 0.834 | +0.083 [0.077, 0.089] | 5.25 | 2.0e-5 |

STAR is better on R_task and CRI everywhere. On the paper's R_time it is slightly **worse** in Large, about equal in Attack Small and only just better in Monte Carlo Small.

Throughput compared with doing nothing (the idea behind the paper's Fig. 6b), as the mean gain after the first failure: Monte Carlo Small 0.044 (BDTR) and 0.079 (STAR); Large 0.100 and 0.124. Attack Small 0.038 and 0.066; Large 0.074 and 0.080.

## Choices the paper leaves open

- `lambda_max` times the time window is not defined. The number of tasks is used, for both methods. This only rescales R_task.
- The start and end times are not defined. The first failure and the mission end (680 s) are used.
- "Steady" throughput is not defined. It means unchanged for 10 s here; 5 s and 20 s are saved as `T_recover_w5` and `T_recover_w20`.
- The per-UAV resilience in the paper's Figs. 9–10 has no formula, so it is not computed.

## Why these metrics fit this benchmark badly

- R_task can exceed 1, because each salvaged task adds 0.5 on top of its own completion.
- The paper's throughput depends on queue lengths. It falls when a drone finishes early or when tasks expire, so a lower value does not always mean worse performance.
- With several failures, the recovery time runs past the last failure for any method. R_time then mostly shows when failures happened.
- The equations contain no deadlines or travel time. Raw completion therefore stays the headline metric.

## Rerun

```matlab
cd('V2/studies/paper_metrics'); run_paper_metrics_study
```

```
python V2/studies/review_stats/analyse.py
```
