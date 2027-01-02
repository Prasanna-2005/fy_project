# NOVEL against equal-compute baselines and ablations

Monte Carlo missions, seeds 4001-4300 (300 missions per scenario and trigger), the same
missions as the [trigger study](../triggers/README.md). The frozen planner (`ef72cad`) was
not changed or tuned on these seeds. The primary cells are Small replanning on each release
and Large replanning every 10 s. Small every 10 s and Large on each release are secondary.

**Completion is the declared headline metric.** R_time and CRI are reported beside it.

## Methods

- **NOVEL:** full frozen planner.
- **GREEDY-FLEET:** whole-fleet earliest-deadline greedy, one start.
- **MS-GREEDY:** the first start is whole-fleet greedy. Each further start repeats whole-fleet
  greedy with a perturbed task order (random swaps of the earliest-deadline order, number of
  swaps = a quarter of the tasks, seeded by mission seed, plan time and start number). The
  plan with the most planned on-time tasks is kept (tie: more total slack).
- **PLAIN-LNS:** greedy start, then ruin-and-recreate with random removal only and cheapest
  insertion (`regretK = 1`). No ejection, no scarcity and no capacity penalty. Same acceptance
  rule as NOVEL (more on-time tasks; tie: more slack).
- **DROP-ONLY:** NOVEL without LNS. **LNS-ONLY:** NOVEL without the ejection step.
- **REGRETK1:** NOVEL with cheapest insertion instead of regret-2.
- **NO-SCARCITY:** NOVEL without scarce-payload protection.
- **NO-CAPACITY:** NOVEL without the capacity penalty.

The two equal-compute baselines and the work counters are in
[NOVEL/matlab/baselines](../../matlab/baselines/). Their counted copies leave the frozen
`novel_plan.m` unchanged.

## Work counter and matching

One unit of work is one queue evaluation (a call of `finishTimes`, which checks a queue's timing
and is used for every insertion-feasibility check and plan score). Every method uses this unit.
NOVEL's total includes its greedy start, the evaluation of that start, the ejection step and
the LNS. The ejection step has no budget (`dropBudgetMs = 0`), so the LNS budget
(50 x 40 = 2000 queue evaluations) is only part of NOVEL's work.

At every replan, MS-GREEDY and PLAIN-LNS run NOVEL on a copy of the current state only to
learn how much work NOVEL would spend there. NOVEL's plan is discarded. The baseline then
searches until its own work reaches that amount. The counting copies check the limit before
starting another start or LNS iteration, and finish the one in progress, so the baselines
usually spend slightly more work than NOVEL. The measurement itself is not counted as baseline
work and is excluded from the reported plan time.

A baseline can stop below NOVEL's work when there is nothing left to search: MS-GREEDY stops
if fewer than two tasks would be placed, and PLAIN-LNS stops if no waiting task is planned.

Reported work is the mean over all planner calls. The two equal-compute baselines lead to
their own mission trajectories, so their matched NOVEL work differs from the work of NOVEL's
own runs. Plan time is the median, over missions, of each mission's median time per replan,
recorded while several MATLAB processes ran at once. All plan times are from this study's runs, so
they are comparable with each other.

## Statistics

Differences are paired by seed and written as **NOVEL minus method**: a positive value means
NOVEL completed more tasks. Confidence intervals are paired percentile bootstrap intervals
(10,000 resamples). W/T/L counts missions where NOVEL completed more, the same, or fewer tasks
than the method. dz is the mean divided by the standard deviation of the per-seed differences.
Two-sided paired Wilcoxon signed-rank tests are Holm-corrected **separately within each
trigger cell, over 7 comparisons**: full NOVEL against MS-GREEDY, PLAIN-LNS, DROP-ONLY,
LNS-ONLY, REGRETK1, NO-SCARCITY and NO-CAPACITY. Comparisons with single-start whole-fleet
greedy are descriptive and outside this family.

NOVEL and GREEDY-FLEET mission metrics are the saved [trigger-study](../triggers/README.md)
results. The work-counting reruns are checked to give the same completed tasks and deadline
misses on every seed, and they provide the work counts and plan times.

## Interpretation

**Equal-compute baselines.** The baselines spent slightly more work than NOVEL on the same
replans (2% to 8% more on average), so the comparison does not favour NOVEL on computation.

- **Small, each release (primary).** NOVEL beats both equal-compute baselines. Against
  multi-start greedy the difference is +0.82 pp [0.56, 1.07], Holm p 7.9e-09. Against plain LNS
  it is +0.50 pp [0.25, 0.75], Holm p 0.001.
- **Large, every 10 s (primary).** NOVEL beats multi-start greedy by +0.26 pp [0.06, 0.45],
  Holm p 0.028. Against plain LNS the difference is +0.19 pp [-0.01, 0.38]. The interval
  includes zero, and the result is not significant (Holm p 0.44). On this cell NOVEL does not
  clearly beat plain LNS at equal work.
- **Small, every 10 s (secondary).** NOVEL beats multi-start greedy by +0.40 pp [0.15, 0.65],
  Holm p 0.017. Against plain LNS it is +0.30 pp [0.06, 0.54]. The uncorrected p is 0.025, but
  after Holm correction p is 0.10, so this is not significant within the cell's family.
- **Large, each release (secondary).** NOVEL beats plain LNS by +0.42 pp [0.21, 0.63], Holm
  p 0.002. Against multi-start greedy the difference is only +0.14 pp [-0.08, 0.36], Holm
  p 0.66, so the two are not distinguishable here.

Both baselines beat single-start whole-fleet greedy in every cell (+0.62 to +1.14 pp). So part
of NOVEL's advantage over greedy is simply extra search. The part that remains over the
equal-compute baselines is smaller, and it is not consistent across cells. NOVEL's advantage
is clearest in Small on each release. In the Large cells one of the two baselines comes close
to NOVEL or matches it.

**Ablations.** Differences are NOVEL minus the variant.

- Removing either the ejection step or the LNS lowers completion significantly in all four
  cells. DROP-ONLY loses 0.43 to 0.63 pp and LNS-ONLY loses 0.25 to 0.64 pp, all Holm p < 0.001.
  Neither component alone reaches full NOVEL, so the gain comes from the two together.
- Cheapest insertion instead of regret-2 (REGRETK1) changes completion by -0.12 to +0.16 pp.
  None of these differences is significant. Regret-2 insertion shows no measurable benefit.
- Without the capacity penalty (NO-CAPACITY), completion differs by at most 0.04 pp, and 211 to
  296 of the 300 missions are ties. The capacity term has no measurable effect.
- Without scarce-payload protection (NO-SCARCITY), completion is lower by 0.05 to 0.40 pp.
  The difference is significant only in Large on each release (+0.40 pp, Holm p 0.006). In the
  other cells it is not significant after correction. Scarcity protection helps weakly, and
  only clearly in one cell.

**Other metrics.** NOVEL has fewer deadline misses than whole-fleet greedy, both equal-compute
baselines and the DROP-ONLY and LNS-ONLY ablations in every cell. NO-CAPACITY has slightly
fewer misses than NOVEL in three cells, and REGRETK1 has fewer in Large on each release
(1,934 vs 1,979). On R_time, NOVEL is below whole-fleet greedy in Large on each release
(0.7851 vs 0.7974), as in the trigger study.

**Limits.** The work unit counts queue evaluations only. It does not count the cost of choosing
which tasks to remove, and it is not wall-clock time. Plan times depend on machine load. The
multi-start baseline uses one perturbation scheme (random swaps of a quarter of the tasks).
A different scheme could do better or worse. NOVEL was not tuned on these seeds.

## Results

### Small, each release (primary)

| Method | Completion % | NOVEL - method, pp [95% CI] | W/T/L | dz | Wilcoxon p | Holm p |
|---|---:|---|---|---:|---:|---:|
| NOVEL | 90.71 | - | - | - | - | - |
| GREEDY-FLEET | 89.17 | +1.54 [1.27, 1.81] | 190/53/57 | 0.64 | 9.1e-22 | outside family |
| MS-GREEDY | 89.90 | +0.82 [0.56, 1.07] | 158/68/74 | 0.37 | 1.3e-09 | 7.9e-09 |
| PLAIN-LNS | 90.22 | +0.50 [0.25, 0.75] | 137/70/93 | 0.22 | 0.00025 | 0.001 |
| DROP-ONLY | 90.13 | +0.58 [0.34, 0.82] | 146/66/88 | 0.27 | 7.8e-06 | 3.9e-05 |
| LNS-ONLY | 90.08 | +0.64 [0.52, 0.75] | 119/170/11 | 0.62 | 2.5e-19 | 1.8e-18 |
| REGRETK1 | 90.55 | +0.16 [-0.07, 0.38] | 112/92/96 | 0.08 | 0.157 | 0.314 |
| NO-SCARCITY | 90.39 | +0.32 [0.08, 0.56] | 125/87/88 | 0.15 | 0.042 | 0.125 |
| NO-CAPACITY | 90.72 | -0.00 [-0.03, 0.02] | 3/294/3 | -0.02 | 0.824 | 0.824 |

| Method | Deadline misses | Median plan ms | Mean work per call | Matched NOVEL work | Work / matched | R_time | CRI |
|---|---:|---:|---:|---:|---:|---:|---:|
| NOVEL | 2,220 | 35.2 | 5,859 | - | - | 0.8824 | 0.9391 |
| GREEDY-FLEET | 2,590 | 5.7 | 661 | - | - | 0.8716 | 0.9245 |
| MS-GREEDY | 2,416 | 31.4 | 6,464 | 6135 | 1.054 | 0.8773 | 0.9320 |
| PLAIN-LNS | 2,339 | 37.4 | 6,295 | 6031 | 1.044 | 0.8755 | 0.9319 |
| DROP-ONLY | 2,359 | 8.0 | 4,053 | - | - | 0.8735 | 0.9320 |
| LNS-ONLY | 2,373 | 30.7 | 2,933 | - | - | 0.8822 | 0.9349 |
| REGRETK1 | 2,258 | 32.8 | 6,088 | - | - | 0.8806 | 0.9369 |
| NO-SCARCITY | 2,297 | 33.8 | 5,996 | - | - | 0.8743 | 0.9340 |
| NO-CAPACITY | 2,219 | 32.6 | 5,849 | - | - | 0.8815 | 0.9385 |

### Large, every 10 s (primary)

| Method | Completion % | NOVEL - method, pp [95% CI] | W/T/L | dz | Wilcoxon p | Holm p |
|---|---:|---|---|---:|---:|---:|
| NOVEL | 94.96 | - | - | - | - | - |
| GREEDY-FLEET | 94.08 | +0.88 [0.69, 1.07] | 174/62/64 | 0.51 | 2.3e-15 | outside family |
| MS-GREEDY | 94.70 | +0.26 [0.06, 0.45] | 142/62/96 | 0.15 | 0.006 | 0.028 |
| PLAIN-LNS | 94.77 | +0.19 [-0.01, 0.38] | 132/54/114 | 0.11 | 0.111 | 0.444 |
| DROP-ONLY | 94.53 | +0.43 [0.25, 0.60] | 147/67/86 | 0.27 | 8e-06 | 4.8e-05 |
| LNS-ONLY | 94.71 | +0.25 [0.17, 0.33] | 87/186/27 | 0.34 | 1.6e-07 | 1.1e-06 |
| REGRETK1 | 94.96 | +0.00 [-0.16, 0.16] | 106/88/106 | 0.00 | 0.947 | 1.000 |
| NO-SCARCITY | 94.88 | +0.07 [-0.11, 0.26] | 118/61/121 | 0.05 | 0.518 | 1.000 |
| NO-CAPACITY | 94.99 | -0.03 [-0.11, 0.05] | 17/261/22 | -0.05 | 0.264 | 0.792 |

| Method | Deadline misses | Median plan ms | Mean work per call | Matched NOVEL work | Work / matched | R_time | CRI |
|---|---:|---:|---:|---:|---:|---:|---:|
| NOVEL | 1,799 | 47.4 | 4,031 | - | - | 0.7717 | 0.9058 |
| GREEDY-FLEET | 2,116 | 3.2 | 470 | - | - | 0.7619 | 0.8940 |
| MS-GREEDY | 1,892 | 31.7 | 4,107 | 3925 | 1.046 | 0.7682 | 0.9013 |
| PLAIN-LNS | 1,866 | 45.1 | 4,122 | 3966 | 1.039 | 0.7627 | 0.8987 |
| DROP-ONLY | 1,953 | 11.0 | 2,699 | - | - | 0.7616 | 0.8969 |
| LNS-ONLY | 1,888 | 42.1 | 2,008 | - | - | 0.7715 | 0.9040 |
| REGRETK1 | 1,799 | 47.5 | 4,087 | - | - | 0.7740 | 0.9062 |
| NO-SCARCITY | 1,826 | 46.8 | 4,070 | - | - | 0.7666 | 0.9016 |
| NO-CAPACITY | 1,788 | 47.2 | 4,023 | - | - | 0.7718 | 0.9059 |

### Small, every 10 s

| Method | Completion % | NOVEL - method, pp [95% CI] | W/T/L | dz | Wilcoxon p | Holm p |
|---|---:|---|---|---:|---:|---:|
| NOVEL | 90.27 | - | - | - | - | - |
| GREEDY-FLEET | 89.08 | +1.19 [0.95, 1.44] | 179/61/60 | 0.56 | 2.9e-17 | outside family |
| MS-GREEDY | 89.88 | +0.40 [0.15, 0.65] | 139/73/88 | 0.18 | 0.003 | 0.017 |
| PLAIN-LNS | 89.97 | +0.30 [0.06, 0.54] | 129/73/98 | 0.14 | 0.025 | 0.102 |
| DROP-ONLY | 89.79 | +0.48 [0.26, 0.70] | 143/73/84 | 0.25 | 5e-05 | 0.0003 |
| LNS-ONLY | 89.95 | +0.33 [0.20, 0.45] | 84/180/36 | 0.29 | 1.5e-06 | 1e-05 |
| REGRETK1 | 90.18 | +0.09 [-0.12, 0.31] | 115/78/107 | 0.05 | 0.459 | 1.000 |
| NO-SCARCITY | 90.22 | +0.05 [-0.17, 0.29] | 101/100/99 | 0.03 | 0.694 | 1.000 |
| NO-CAPACITY | 90.28 | -0.01 [-0.03, 0.01] | 1/296/3 | -0.06 | 0.424 | 1.000 |

| Method | Deadline misses | Median plan ms | Mean work per call | Matched NOVEL work | Work / matched | R_time | CRI |
|---|---:|---:|---:|---:|---:|---:|---:|
| NOVEL | 2,326 | 37.8 | 4,660 | - | - | 0.8801 | 0.9350 |
| GREEDY-FLEET | 2,612 | 1.9 | 301 | - | - | 0.8753 | 0.9262 |
| MS-GREEDY | 2,421 | 31.2 | 4,634 | 4540 | 1.021 | 0.8801 | 0.9332 |
| PLAIN-LNS | 2,397 | 38.2 | 4,520 | 4360 | 1.037 | 0.8736 | 0.9304 |
| DROP-ONLY | 2,441 | 7.0 | 3,098 | - | - | 0.8757 | 0.9309 |
| LNS-ONLY | 2,404 | 29.3 | 2,001 | - | - | 0.8800 | 0.9336 |
| REGRETK1 | 2,348 | 38.8 | 4,642 | - | - | 0.8782 | 0.9341 |
| NO-SCARCITY | 2,339 | 41.7 | 4,637 | - | - | 0.8734 | 0.9318 |
| NO-CAPACITY | 2,324 | 40.7 | 4,651 | - | - | 0.8798 | 0.9349 |

### Large, each release

| Method | Completion % | NOVEL - method, pp [95% CI] | W/T/L | dz | Wilcoxon p | Holm p |
|---|---:|---|---|---:|---:|---:|
| NOVEL | 94.46 | - | - | - | - | - |
| GREEDY-FLEET | 93.18 | +1.27 [1.04, 1.51] | 190/46/64 | 0.62 | 3.1e-21 | outside family |
| MS-GREEDY | 94.32 | +0.14 [-0.08, 0.36] | 138/48/114 | 0.07 | 0.219 | 0.658 |
| PLAIN-LNS | 94.03 | +0.42 [0.21, 0.63] | 146/60/94 | 0.23 | 0.00031 | 0.002 |
| DROP-ONLY | 93.83 | +0.63 [0.42, 0.84] | 168/46/86 | 0.33 | 2.7e-08 | 1.6e-07 |
| LNS-ONLY | 94.06 | +0.40 [0.31, 0.49] | 113/164/23 | 0.47 | 4e-13 | 2.8e-12 |
| REGRETK1 | 94.58 | -0.12 [-0.33, 0.08] | 113/59/128 | -0.07 | 0.294 | 0.658 |
| NO-SCARCITY | 94.06 | +0.40 [0.19, 0.61] | 142/59/99 | 0.21 | 0.001 | 0.006 |
| NO-CAPACITY | 94.49 | -0.04 [-0.15, 0.07] | 43/211/46 | -0.04 | 0.698 | 0.698 |

| Method | Deadline misses | Median plan ms | Mean work per call | Matched NOVEL work | Work / matched | R_time | CRI |
|---|---:|---:|---:|---:|---:|---:|---:|
| NOVEL | 1,979 | 51.4 | 6,552 | - | - | 0.7851 | 0.9104 |
| GREEDY-FLEET | 2,437 | 11.1 | 1,145 | - | - | 0.7974 | 0.9099 |
| MS-GREEDY | 2,028 | 39.6 | 7,061 | 6549 | 1.078 | 0.7773 | 0.9057 |
| PLAIN-LNS | 2,131 | 53.1 | 6,992 | 6689 | 1.045 | 0.7909 | 0.9100 |
| DROP-ONLY | 2,205 | 15.1 | 5,036 | - | - | 0.7981 | 0.9144 |
| LNS-ONLY | 2,123 | 45.4 | 3,422 | - | - | 0.7849 | 0.9081 |
| REGRETK1 | 1,934 | 48.7 | 6,201 | - | - | 0.7805 | 0.9080 |
| NO-SCARCITY | 2,122 | 47.5 | 7,120 | - | - | 0.7997 | 0.9157 |
| NO-CAPACITY | 1,965 | 45.9 | 6,491 | - | - | 0.7863 | 0.9116 |

### Each method against whole-fleet greedy (descriptive)

| Method | Small, each release (primary) | Large, every 10 s (primary) | Small, every 10 s | Large, each release |
|---|---|---|---|---|
| NOVEL | +1.54 [1.27, 1.81] | +0.88 [0.69, 1.08] | +1.19 [0.95, 1.43] | +1.27 [1.04, 1.51] |
| MS-GREEDY | +0.72 [0.44, 1.01] | +0.62 [0.41, 0.83] | +0.80 [0.53, 1.06] | +1.14 [0.88, 1.40] |
| PLAIN-LNS | +1.05 [0.77, 1.32] | +0.69 [0.49, 0.90] | +0.90 [0.64, 1.16] | +0.85 [0.62, 1.08] |
| DROP-ONLY | +0.96 [0.82, 1.11] | +0.45 [0.37, 0.54] | +0.71 [0.59, 0.84] | +0.64 [0.53, 0.76] |
| LNS-ONLY | +0.90 [0.63, 1.17] | +0.63 [0.44, 0.82] | +0.87 [0.61, 1.12] | +0.87 [0.64, 1.10] |
| REGRETK1 | +1.38 [1.10, 1.67] | +0.88 [0.67, 1.09] | +1.10 [0.84, 1.37] | +1.40 [1.14, 1.66] |
| NO-SCARCITY | +1.22 [0.95, 1.50] | +0.81 [0.63, 0.99] | +1.14 [0.90, 1.38] | +0.88 [0.64, 1.11] |
| NO-CAPACITY | +1.55 [1.27, 1.82] | +0.91 [0.72, 1.10] | +1.20 [0.96, 1.45] | +1.31 [1.08, 1.54] |

### Breakdown of NOVEL's work per replan

| Cell | Greedy start | Start evaluation + ejection step | LNS | Total | Start evaluation + ejection share |
|---|---:|---:|---:|---:|---:|
| Small, each release (primary) | 657 | 2,936 | 2,265 | 5,859 | 50.1% |
| Large, every 10 s (primary) | 464 | 2,032 | 1,535 | 4,031 | 50.4% |
| Small, every 10 s | 299 | 2,668 | 1,694 | 4,660 | 57.2% |
| Large, each release | 1,105 | 3,145 | 2,302 | 6,552 | 48.0% |

![NOVEL against baselines and ablations](plots/novel_vs_baselines_ablations.png)

![Methods against whole-fleet greedy](plots/methods_vs_greedy.png)

## Validity

[verify_baselines.m](../../matlab/baselines/verify_baselines.m) checks that the counted copies
reproduce the frozen NOVEL and greedy planners under all five triggers, that the baselines are
deterministic, and that after every planner call the queues are consistent, no task is in two
queues, every waiting task is on a capable UAV and on time, and the task being executed stays
first in its queue.

Result: all checks passed. The output is in [matlab/baselines/verify_baselines_result.txt](../../matlab/baselines/verify_baselines_result.txt). On some replans with every-10-s triggering, a baseline stopped below NOVEL's work because there was nothing left to search (minimum per-call ratio 0.000 to 0.006). Averaged over each mission, baseline work was never below 0.999 of the matched NOVEL work.

## Files and rerun

- `run_final_study.m`: runs one scenario, trigger, method and seed range.
- `launch_final.ps1`: runs all cells in separate MATLAB processes, 25 seeds per process, and
  skips parts that already exist. Run it again to recompute any missing part.
- `final_stats.py`: merges the parts, writes the summary CSVs and `results/tables.md`, and
  draws the plots. It reads the merged CSVs when the parts are absent.

From `V3`: `python NOVEL/studies/final/final_stats.py`.
