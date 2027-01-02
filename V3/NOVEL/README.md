# NOVEL: greedy-seeded replanner with ejection moves, regret-2 insertion and ruin-and-recreate

**Current comparison:** [fresh-seed study with matched replanning triggers](studies/triggers/README.md).
The results below are from the earlier evaluation, which replanned only on payload failures.
Greedy on a timer scored higher than NOVEL on failures only.

Centralised replanner for UAV swarm task reallocation with heterogeneous payload
failures and hard deadlines. It is compared with the whole-fleet deadline-first
greedy baseline in `GREEDY/` on the same simulator, missions, seeds and metrics.

## Earlier evaluation (pre-freeze, failures only)

**These tables are the earlier evaluation, committed in `4763391`, before `ef72cad` changed
`novel_plan.m` (release trigger for both engines, removal of the no-op regret step). They
replan only on payload failures. The headline results are now the fresh-seed study with
matched replanning triggers: [studies/triggers/README.md](studies/triggers/README.md).
The equal-compute baselines and the 300-run ablations are in
[studies/final/README.md](studies/final/README.md).

Completion is the declared headline metric.

NOVEL completes more tasks on time than whole-fleet greedy in every data set.
Paired difference in completion (percentage points), bootstrap 95% CI, wins/ties/losses,
and Wilcoxon signed-rank p with Holm correction over these 24 rows:

| Data | NOVEL | Greedy (whole fleet) | Difference [95% CI] | W/T/L | Holm p |
|---|---:|---:|---|---|---:|
| Monte Carlo Small (300 seeds) | 83.88 | 82.62 | +1.26 [1.07, 1.46] | 177/96/27 | < 0.0001 |
| Monte Carlo Large (300 seeds) | 90.78 | 89.82 | +0.96 [0.80, 1.11] | 192/69/39 | < 0.0001 |
| Attack Small (30 seeds, 9 cases, per seed) | 78.31 | 77.29 | +1.02 [0.83, 1.22] | 29/1/0 | 0.0001 |
| Attack Large (30 seeds, 9 cases, per seed) | 83.99 | 83.10 | +0.89 [0.72, 1.05] | 29/0/1 | 0.0001 |
| Held-out Small (seeds 2001-2100) | 83.80 | 82.86 | +0.94 [0.63, 1.26] | 56/33/11 | < 0.0001 |
| Held-out Large (seeds 2001-2100) | 91.03 | 89.91 | +1.13 [0.86, 1.40] | 71/14/15 | < 0.0001 |

All 18 attack cases (strategy x strength x scenario) have a positive mean difference
and a bootstrap CI above 0. After Holm correction over the 24 rows, 15 of the 18 are
below 0.05; Small Random 55% (+0.79), Small Balanced 70% (+0.71) and Large Balanced 55%
(+0.69) are at 0.057. Their uncorrected p-values are 0.019 to 0.024.

Completion (%) of all methods:

| Data | BDTR | Greedy (affected) | Greedy (whole fleet) | STAR | NOVEL |
|---|---:|---:|---:|---:|---:|
| Monte Carlo Small | 68.24 | 72.67 | 82.62 | 81.24 | **83.88** |
| Monte Carlo Large | 70.99 | 77.73 | 89.82 | 88.74 | **90.78** |
| Attack Small | 65.02 | 68.56 | 77.29 | 75.94 | **78.31** |
| Attack Large | 67.36 | 72.36 | 83.10 | 82.40 | **83.99** |
| Held-out Small | 68.65 | 73.12 | 82.86 | 81.49 | **83.80** |
| Held-out Large | 71.12 | 77.84 | 89.91 | 88.63 | **91.03** |

NOVEL also beats STAR in every data set (+1.6 to +2.6 pp, all Holm p < 0.0001).

![Completion by method](plots/completion_by_method.png)

![NOVEL against whole-fleet greedy per cell](plots/novel_vs_greedy_by_cell.png)

### Planning time

Median solver time per replan, from the run CSVs (measured while runs shared the
machine, so treat them as indicative): NOVEL about 47-72 ms, whole-fleet greedy
about 4-7 ms, STAR about 15-44 ms. NOVEL is slower than greedy but stays well
under a second per replan.

## Ablations (superseded)

**Superseded** by the 300-run ablations on fresh seeds in [studies/final/README.md](studies/final/README.md).
The row "Without regret-2 insertion" is the earlier NO-REGRET variant. It switched off only
the separate regret step, which was a no-op (`useRegret` is unused), so it could not differ
from full NOVEL. Regret-2 insertion itself is tested by REGRETK1 (cheapest insertion).

First 30 Monte Carlo runs of each scenario, completion difference to whole-fleet greedy (pp):

| Variant | Small | Large |
|---|---:|---:|
| NOVEL (all on) | +1.12 | +1.14 |
| Without regret-2 insertion | +1.12 | +1.14 |
| Without dropping | +0.62 | +0.44 |
| Without scarce-payload protection | +1.00 | +1.00 |
| Without ruin-and-recreate | +0.83 | +0.92 |
| Without capacity term | +1.04 | +1.14 |
| All components off (= greedy start) | 0.00 | 0.00 |
| LNS budget 200 instead of 50 | +1.12 | +1.19 |

Dropping contributes most, then the LNS, then scarcity protection. Regret-2
insertion and the capacity term make no measurable difference on these 30 runs.

![Ablations](plots/novel_ablations.png)

## How the planner works

By default the simulator calls the planner only when a payload fails (same trigger as greedy).
When a task is released, both methods initially assign it by priority to the capable drone
with the shortest queue. Two optional triggers, off by default and identical for greedy and
NOVEL, add replanning: `cfg.replanOnRelease = true` replans on every tick with a task release,
and `cfg.replanEverySec = N` replans every N seconds. If several triggers fall on the same
tick, the planner runs once (a failure replan covers the newly released tasks).

0. **Start from greedy.** Run the unchanged whole-fleet greedy (`greedy_plan(..., true)`).
1. **Exhaustive remove-one-and-reinsert (ejection move).** Try removing each planned waiting task and
   refilling with regret insertion. Keep the removal that gives the most on-time
   tasks. Repeat until no removal helps.
2. **Scarce-payload protection.** Charge a penalty for putting a task on a drone
   whose remaining payloads are scarcer than those of another drone that could do it.
3. **Ruin-and-recreate (LNS).** Within a deterministic work budget, remove 2-6
   planned tasks (random, related, or worst slack), reinsert with regret insertion,
   and keep the plan if it has more on-time tasks, or the same number with more slack.

Re-insertion uses regret-2: the task whose best place is much better than its second-best
place is inserted first. `regretK = 1` instead inserts the cheapest (task, position) pair each time.
The earlier separate regret-insertion step before dropping was a no-op and has been removed;
the earlier ablation labelled NO-REGRET switched off only that step.

The final plan is never worse than the greedy start on the internal objective
(planned on-time tasks). This does **not** mean mission completion is never worse:
later releases and failures change the situation, and in the fresh-seed trigger study
NOVEL completed fewer tasks than whole-fleet greedy on 32 to 69 of the 300 missions in
each cell. The timing model, deadline rule and locked active task are exactly greedy's.

The LNS budget is counted in queue evaluations (`budgetMode = 'work'`), so the same
seed always gives the same plan. `verify_novel` checks this.

## Tuning

Parameters were chosen on tuning seeds 3001-3030 only (Monte Carlo setting), which do
not overlap the evaluation seeds (attack 1-30, Monte Carlo 1001-1300, held-out 2001-2100).
A larger LNS budget (500) with removal size up to 8 scored higher on the tuning seeds
(Small 85.08 vs 84.38, Large 91.92 vs 91.33) but its full evaluation did not finish
before the reporting time, so the reported results use the earlier setting
(budget 50, removal size up to 6). See `tuning/`. `tuning/novel_regenerate_tuning.m` regenerates the tuning CSVs with the current code
into `tuning/regenerated/`.
Seeds 2001-2100 were not used for tuning, but greedy and STAR results on them existed before
NOVEL was designed. Seeds 4001-4300 in `studies/triggers` are fresh.

## Files

| File | Purpose |
|---|---|
| `matlab/novel_plan.m` | The planner. |
| `matlab/novel_params.m` | Parameters and ablation switches. |
| `matlab/novel_sim.m` | Copy of `GREEDY/matlab/greedy_sim.m`. Besides the planner call it adds the `opts` argument and the modes 'greedy-fleet' and 'greedy'. |
| `matlab/novel_run_cases.m` | Runs cases for NOVEL, GREEDY-FLEET, GREEDY, BDTR, STAR (parfor). |
| `matlab/run_novel.m` | NOVEL and GREEDY-FLEET on attack and Monte Carlo cases. |
| `matlab/run_novel_affected.m` | Affected-only greedy through the same runner. |
| `matlab/run_novel_heldout.m` | Held-out seeds 2001-2100. |
| `matlab/run_novel_ablations.m` | Component ablations. |
| `matlab/verify_novel.m` | Engine equivalence, all-off equivalence, determinism, queue validity. |
| `stats/novel_compare.py` | Paired tests, summary tables and plots. |

## Rerun

```matlab
cd('NOVEL/matlab');
verify_novel
run_novel
run_novel_affected
run_novel_heldout
run_novel_ablations
```

```
python NOVEL/stats/novel_compare.py
```

## Demo

`demo/matlab/demo_run.m` accepts `method = 'novel'` and `'greedy-fleet'`. The demo
result for NOVEL matches `novel_sim` on the same mission (checked on MC Small seed 1003).
The frontend method list was not changed.

## Caveats

- The gain over whole-fleet greedy is about 1 pp. It is consistent and significant,
  but modest.
- Three of the 18 attack cases are not significant after Holm correction over the 24 headline
rows (0.057). Over the broader family of 90 tests in `summary_attack_cells.csv`, 8 of the 18
attack cases are not significant. The fresh-seed study uses one predefined family: 10 comparisons
(5 triggers x 2 scenarios).
- The internal objective is planned on-time tasks, which is not identical to mission
  completion because later releases and failures change the situation.
- Solver times were measured under parallel load.
