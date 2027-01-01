# This project's own scores (secondary)

These scores were made for this project. The main results use completion, deadline misses and the BDTR paper's Eqs. 5–7 instead ([metrics README](../../shared/metrics/README.md)).

| Column | Name | What it measures |
|---|---|---|
| `priorityCompletionScore` | Priority-weighted completion | Share of total task priority that was completed, plus a small bonus for salvaged tasks |
| `completionTimeScore` | Post-failure completion-time score | How early tasks finish after the first failure; unfinished tasks count as the mission end |
| `completionTimelinessScore` | Completion-timeliness score | 50/50 average of the two scores above |

The CSVs also hold `salvageFraction` (share of at-risk tasks still completed), `meanPostCompTime`, and two older queue-based scores (`queueRecoveryScore`, `queueCompositeScore`). The queue-based scores look better when tasks expire and leave the queue, so they should not be used as evidence.

## Why they are secondary

- They are our own definitions, so other papers' results cannot be compared with them.
- Earlier versions of this project called them `R_task`, `R_time` and `CRI`, the same names as the paper's different equations. That was confusing.
- They mostly repeat what completion already shows, because unfinished tasks lower all three.

They are still useful for one question: do the results change when high-priority tasks count more? They do not.

## Results

Means. The difference is STAR − BDTR with a paired 95% CI; attack runs are averaged per seed first. Every Holm-corrected Wilcoxon p-value is 1.1e-5 or lower (12 tests).

| Data | Score | BDTR | STAR | Difference [95% CI] | dz |
|---|---|---:|---:|---:|---:|
| Monte Carlo Small | Priority-weighted completion | 0.684 | 0.830 | +0.146 [0.140, 0.151] | 3.08 |
| | Completion-time score | 0.572 | 0.652 | +0.080 [0.077, 0.083] | 2.82 |
| | Completion-timeliness score | 0.628 | 0.741 | +0.113 [0.109, 0.117] | 3.05 |
| Monte Carlo Large | Priority-weighted completion | 0.712 | 0.896 | +0.184 [0.179, 0.189] | 4.20 |
| | Completion-time score | 0.601 | 0.719 | +0.118 [0.115, 0.121] | 4.38 |
| | Completion-timeliness score | 0.656 | 0.808 | +0.151 [0.147, 0.155] | 4.35 |
| Attack Small | Priority-weighted completion | 0.649 | 0.771 | +0.122 [0.113, 0.131] | 5.10 |
| | Completion-time score | 0.559 | 0.626 | +0.068 [0.061, 0.074] | 4.03 |
| | Completion-timeliness score | 0.604 | 0.698 | +0.095 [0.087, 0.102] | 4.71 |
| Attack Large | Priority-weighted completion | 0.672 | 0.825 | +0.153 [0.145, 0.160] | 7.44 |
| | Completion-time score | 0.582 | 0.686 | +0.104 [0.099, 0.109] | 7.47 |
| | Completion-timeliness score | 0.627 | 0.755 | +0.128 [0.122, 0.135] | 7.52 |

`plots/` holds the earlier figures of these scores for each method.

## Rerun

```matlab
cd('V2/studies/own_metrics'); run_own_metrics_study
```

```
python V2/studies/review_stats/analyse.py
```
