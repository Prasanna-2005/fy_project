# NOVEL and whole-fleet greedy under the same replanning triggers

Fresh Monte Carlo missions: seeds 4001-4300, 300 missions for Small and 300 for Large
(Random, 55% attack). The planner code was frozen in commit `ef72cad` before these runs.
No parameter was tuned on these seeds. Both methods use the default parameters.

## Completion

| Scenario | Trigger | NOVEL % | Greedy (whole fleet) % | NOVEL - greedy, pp [95% CI] | W/T/L | dz | Wilcoxon p | Holm p |
|---|---|---:|---:|---|---|---:|---:|---:|
| Small | failures only | 84.65 | 83.65 | +1.00 [0.82, 1.18] | 162/106/32 | 0.63 | 4.73e-21 | 3.79e-20 |
| Small | failures + each release | 90.71 | 89.17 | +1.54 [1.27, 1.81] | 190/53/57 | 0.64 | 7.6e-22 | 7.6e-21 |
| Small | failures + every 60 s | 88.58 | 87.31 | +1.27 [1.05, 1.49] | 179/81/40 | 0.66 | 9.19e-21 | 6.43e-20 |
| Small | failures + every 30 s | 89.81 | 88.53 | +1.27 [1.04, 1.51] | 187/59/54 | 0.61 | 1.43e-19 | 8.61e-19 |
| Small | failures + every 10 s | 90.27 | 89.08 | +1.19 [0.94, 1.44] | 179/61/60 | 0.56 | 1.11e-16 | 4.43e-16 |
| Large | failures only | 91.15 | 90.20 | +0.96 [0.77, 1.14] | 185/63/52 | 0.59 | 4.37e-19 | 2.19e-18 |
| Large | failures + each release | 94.46 | 93.18 | +1.27 [1.04, 1.51] | 190/46/64 | 0.62 | 1.4e-21 | 1.26e-20 |
| Large | failures + every 60 s | 93.08 | 92.25 | +0.82 [0.63, 1.02] | 166/65/69 | 0.48 | 9.3e-14 | 1.86e-13 |
| Large | failures + every 30 s | 94.51 | 93.74 | +0.77 [0.58, 0.96] | 166/65/69 | 0.45 | 1.99e-12 | 1.99e-12 |
| Large | failures + every 10 s | 94.96 | 94.08 | +0.88 [0.69, 1.08] | 174/62/64 | 0.51 | 1.97e-15 | 5.92e-15 |

Differences are paired by seed. Confidence intervals are paired percentile bootstrap
intervals (10,000 resamples). W/T/L counts missions where NOVEL completed more, the same,
or fewer tasks than greedy. Two-sided paired Wilcoxon signed-rank tests are Holm-corrected
over one family: **the 10 comparisons above (5 triggers x 2 scenarios), completion only**.
dz is the paired Cohen's dz (mean divided by the standard deviation of the per-seed differences).

**Completion is the declared headline metric.** The BDTR paper's R_time and CRI are reported beside it:

| Scenario | Trigger | R_time NOVEL | R_time greedy | CRI NOVEL | CRI greedy |
|---|---|---:|---:|---:|---:|
| Small | failures only | 0.8804 | 0.8788 | 0.9097 | 0.9024 |
| Small | failures + each release | 0.8824 | 0.8716 | 0.9391 | 0.9245 |
| Small | failures + every 60 s | 0.8812 | 0.8745 | 0.9286 | 0.9180 |
| Small | failures + every 30 s | 0.8818 | 0.8782 | 0.9348 | 0.9246 |
| Small | failures + every 10 s | 0.8801 | 0.8753 | 0.9350 | 0.9262 |
| Large | failures only | 0.7880 | 0.7792 | 0.8975 | 0.8872 |
| Large | failures + each release | 0.7851 | 0.7974 | 0.9104 | 0.9099 |
| Large | failures + every 60 s | 0.7861 | 0.7770 | 0.9047 | 0.8949 |
| Large | failures + every 30 s | 0.7774 | 0.7654 | 0.9062 | 0.8961 |
| Large | failures + every 10 s | 0.7717 | 0.7619 | 0.9058 | 0.8940 |

NOVEL is higher on CRI in all 10 cells. It is higher on R_time in 9 cells, but lower in
Large on each release (0.7851 vs 0.7974), even though its completion is higher there.

## Planning time and deadline misses

| Scenario | Trigger | NOVEL ms, median / p95 | Greedy ms, median / p95 | NOVEL deadline misses | Greedy deadline misses | Fewer misses |
|---|---|---:|---:|---:|---:|---:|
| Small | failures only | 79.0 / 154.0 | 5.8 / 7.5 | 3,675 | 3,915 | 6.1% |
| Small | failures + each release | 37.2 / 100.0 | 6.0 / 9.3 | 2,220 | 2,590 | 14.3% |
| Small | failures + every 60 s | 49.3 / 168.0 | 4.1 / 7.8 | 2,732 | 3,037 | 10.0% |
| Small | failures + every 30 s | 44.8 / 134.6 | 3.2 / 7.9 | 2,437 | 2,743 | 11.2% |
| Small | failures + every 10 s | 42.1 / 118.6 | 2.3 / 7.5 | 2,326 | 2,612 | 10.9% |
| Large | failures only | 98.8 / 249.4 | 10.2 / 14.7 | 3,168 | 3,512 | 9.8% |
| Large | failures + each release | 50.7 / 118.8 | 10.9 / 16.6 | 1,979 | 2,437 | 18.8% |
| Large | failures + every 60 s | 72.7 / 244.0 | 9.1 / 23.8 | 2,476 | 2,773 | 10.7% |
| Large | failures + every 30 s | 68.8 / 188.1 | 7.3 / 20.4 | 1,958 | 2,236 | 12.4% |
| Large | failures + every 10 s | 54.5 / 142.7 | 4.0 / 21.0 | 1,799 | 2,116 | 15.0% |

Planning times are the median, over missions, of each mission's median and 95th-percentile
time per replan. They were recorded while up to six MATLAB processes ran at once.

## Triggers

- **Failures only:** replan when a payload fails (the default in the earlier evaluation).
- **Each release:** also replan on every tick when one or more tasks are released.
- **Every 60, 30 or 10 s:** also replan on that timer.

Newly released tasks are first assigned by priority to the capable drone with the shortest
queue, as before. If a failure and another trigger occur on the same tick, the failure
replan already includes the released tasks, so the planner runs only once for that tick.
Both methods use exactly the same triggers. `verify_novel` checks, for every trigger, that
`novel_sim` in greedy-fleet mode equals `greedy_sim` and that NOVEL with all components off
equals whole-fleet greedy. The log of a re-run on the frozen planner (commit `a40d28b`,
`novel_plan.m` unchanged since `ef72cad`) is `results/verify_novel_postfreeze.log`:
all 20 checks (Small and Large, runs 1 and 2, all five triggers) passed.

## Interpretation

- NOVEL has higher mean completion than whole-fleet greedy under every matched trigger in
  both scenarios. All 10 differences are significant after Holm correction, and all 95%
  confidence intervals are above zero.
- Changing the trigger frequency gives a larger gain than changing the planner. For greedy,
  moving from failures only to replanning on each release adds
  5.52 pp in Small.
  NOVEL on failures only (84.65% Small, 91.15% Large)
  is worse than greedy under any of the more frequent triggers.
- The advantage of NOVEL does not disappear when greedy also replans on release or on a
  timer. So the earlier gain cannot be explained only by the priority-based, deadline-blind
  assignment of newly released tasks: NOVEL still adds about 1 pp when greedy repairs that
  assignment immediately or soon afterwards. This study does not isolate which NOVEL
  component produces the gain.
- The best trigger differs slightly by scenario. In Small, NOVEL is best on each release;
  in Large, it is best every 10 s. In Small, greedy every 10 s and greedy on each release are close.
  Paired by seed, NOVEL on each release minus NOVEL every 10 s is +0.44 pp [0.19, 0.69] in Small
  (Wilcoxon p 0.0002, dz 0.20, W/T/L 143/65/92). NOVEL every 10 s minus NOVEL on each release is
  +0.50 pp [0.30, 0.71] in Large (Wilcoxon p 1.8e-05, dz 0.27, W/T/L 154/55/91).
  These two tests are descriptive and are **outside** the Holm family of 10 comparisons above.
  See `results/best_trigger_tests.csv`.
- NOVEL takes roughly 4.6 to 18.6 times as long per replan as greedy under the same trigger
  (ratio of the median times in the table above: 4.64 in Large on each release, 18.56 in
  Small every 10 s), but its median stays around 100 ms or less.
- This is a consistent but modest empirical improvement. The components are established
  local-search techniques; this study does not establish algorithmic novelty.

## Not run

The optional equal-compute baselines (multi-start randomised greedy and plain LNS) and the
300-run ablations were not run in this study.
They were run afterwards on the same seeds; see [studies/final](../final/README.md). NOVEL uses more computation than the greedy
baseline compared here.

## Files

- `run_trigger_study.m`: runs one scenario, trigger, method and seed range through `novel_sim`.
- `launch_triggers.ps1`: runs the full set in separate MATLAB processes, 50 seeds per process,
  and skips parts that already exist.
- `trigger_stats.py`: merges the parts, checks that every combination has seeds 4001-4300,
  and writes `results/runs_<method>_<trigger>_<scenario>.csv`, `results/summary_triggers.csv`
  (with dz and CRI) and `results/best_trigger_tests.csv`.
- `results/verify_novel_postfreeze.log`: re-run of `verify_novel` on the frozen planner.

From `V3`: `python NOVEL/studies/triggers/trigger_stats.py`.
