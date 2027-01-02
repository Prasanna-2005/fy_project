# Deadline-aware greedy baseline

BDTR ignores deadlines, so beating it does not show that STAR's own design is needed. This baseline uses deadlines in the simplest way.

**Rule:** after a payload failure, take tasks by earliest deadline. Put each one at the queue position, on any capable UAV, that adds the least time, as long as it meets its deadline and makes no on-time task late. If nothing fits, the task waits for the next replan. In affected-only greedy, placed tasks are never moved again: no chains, no displacement and no refinement. Whole-fleet greedy is different: on each replan it takes every waiting task out of every queue and places all of them again, so a waiting task can move to another UAV or position.

| Version | Which tasks are re-inserted |
|---|---|
| Greedy (affected tasks) | Only tasks that lost their payload, plus tasks that did not fit earlier |
| Greedy (whole fleet) | Every waiting task in the fleet, the same scope STAR uses |

The missions, seeds, start, arrivals, failure trigger, physics and metrics are the same as for BDTR and STAR. The rule was fixed before the runs and was not tuned. The whole-fleet version was planned as the fairer comparison before any results were seen.

## Results

| Data | BDTR | Greedy (affected) | Greedy (whole fleet) | STAR |
|---|---:|---:|---:|---:|
| **Completion, %** | | | | |
| Monte Carlo Small | 68.24 | 72.67 | **82.62** | 81.24 |
| Monte Carlo Large | 70.99 | 77.73 | **89.82** | 88.74 |
| Attack Small | 65.02 | 68.56 | **77.29** | 75.94 |
| Attack Large | 67.36 | 72.36 | **83.10** | 82.40 |
| Held-out Small | 68.65 | 73.12 | **82.86** | 81.49 |
| Held-out Large | 71.12 | 77.84 | **89.91** | 88.63 |
| **Deadline misses** | | | | |
| Monte Carlo Small | 7,596 | 6,533 | **4,145** | 4,477 |
| Monte Carlo Large | 10,441 | 8,016 | **3,663** | 4,054 |
| Attack Small | 7,291 | 6,528 | **4,641** | 4,934 |
| Attack Large | 10,114 | 8,492 | **5,013** | 5,241 |
| **CRI (Eq. 7)** | | | | |
| Monte Carlo Small | 0.798 | 0.836 | 0.892 | 0.883 |
| Monte Carlo Large | 0.779 | 0.831 | 0.882 | 0.880 |
| Attack Small | 0.779 | 0.811 | 0.858 | 0.847 |
| Attack Large | 0.751 | 0.789 | 0.830 | 0.834 |

![Completion by method](plots/completion_by_method.png)

Paired completion differences in percentage points, with 95% CI, dz and Holm-corrected Wilcoxon p (120 tests over all data sets and metrics; attack runs averaged per seed):

| Data | STAR − Greedy (affected) | Greedy (affected) − BDTR | STAR − Greedy (whole fleet) |
|---|---|---|---|
| Monte Carlo Small | +8.57 [8.13, 9.00], dz 2.23, p 3e-48 | +4.43 [4.05, 4.80], dz 1.34, p 5e-42 | **−1.38** [−1.73, −1.03], dz −0.45, p 7e-11 |
| Monte Carlo Large | +11.01 [10.63, 11.38], dz 3.32, p 8e-49 | +6.74 [6.42, 7.06], dz 2.40, p 8e-49 | **−1.09** [−1.35, −0.83], dz −0.47, p 6e-12 |
| Attack Small | +7.38 [6.61, 8.15], dz 3.56, p 1e-4 | +3.53 [3.11, 3.95], dz 3.13, p 1e-4 | **−1.36** [−1.80, −0.91], dz −1.14, p 8e-4 |
| Attack Large | +10.03 [9.48, 10.59], dz 6.80, p 1e-4 | +5.01 [4.58, 5.44], dz 4.35, p 1e-4 | **−0.70** [−0.99, −0.41], dz −0.91, p 0.004 |

On the held-out seeds, STAR minus greedy (whole fleet) is −1.38 pp (Small) and −1.28 pp (Large), both significant.

![STAR against both greedy versions](plots/star_vs_greedy_by_attack.png)

- In each of the 18 attack cases, STAR beats the affected-only version and has a slightly lower mean than the whole-fleet version. Only one of the 18 whole-fleet differences is significant by itself after correction (Small Random 55%).
- STAR is slightly better than greedy (whole fleet) on R_time in Monte Carlo Large (+0.011, p 0.004). On CRI, STAR is lower in Small and not clearly different in Large.
- Weighting tasks by priority does not favour STAR. In Monte Carlo, priority-weighted completion is 0.829 (greedy) and 0.830 (STAR) in Small, and 0.906 and 0.896 in Large. No test was run on these.
- Planning is also faster. Median time per replan over 20 missions: 4.5 ms (greedy, whole fleet) and 18.7 ms (STAR) in Small; 7.6 ms and 27.3 ms in Large. The solver times in the CSVs were measured while many runs shared the machine, so do not compare those.

## What it means

- STAR clearly beats BDTR and a greedy rule that only repairs the affected tasks.
- STAR does **not** beat a simple earliest-deadline greedy rule with the same scope. It is about 1 pp worse.
- The gain therefore comes from replanning the whole fleet's queues with deadlines, not from STAR's cost function, relocation chains or refinement.

This does not show why the greedy rule is slightly better. Possible reasons are that STAR keeps most of the original priority-based order and charges a cost for moving tasks to another UAV. Neither was tested.

## Files and rerun

`matlab/greedy_plan.m` is the rule. `matlab/greedy_sim.m` is a copy of STAR's simulator with only the planner call changed. `verify_greedy.m` checks that it reproduces STAR exactly with STAR's planner, matches BDTR before the first failure and without failures, and only makes plans that meet deadlines.

```matlab
cd('GREEDY/matlab'); verify_greedy; run_greedy
cd('studies/heldout_seeds'); run_heldout_study
```

```
python studies/review_stats/compare_methods.py
```

Tables: `results/summary_means.csv`, `summary_tests.csv` (all metrics) and `summary_attack_cells.csv`.
