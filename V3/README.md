# Payload-failure recovery for UAV fleets: BDTR, greedy, STAR and NOVEL

**Current method: NOVEL** ([NOVEL/README.md](NOVEL/README.md)). Its headline results are the
fresh-seed study with matched replanning triggers ([NOVEL/studies/triggers/README.md](NOVEL/studies/triggers/README.md)),
with equal-compute baselines and ablations in [NOVEL/studies/final/README.md](NOVEL/studies/final/README.md).
The tables in this file are the earlier BDTR, greedy and STAR comparison.

When a UAV payload fails, some of its tasks must move to other UAVs. This folder compares these methods:

- **BDTR:** the method of Zeng et al. (the baseline). It does not use deadlines when it moves tasks.
- **Greedy:** a simple deadline-aware baseline. It re-inserts tasks by earliest deadline, either only the affected tasks or the whole fleet's.
- **STAR:** the earlier method of this project. It replans the whole fleet's queues with deadlines and travel in mind.
- **NOVEL:** the current method. It starts from the whole-fleet greedy plan and improves it with ejection moves, scarce-payload protection and ruin-and-recreate search.

All start from the same task assignment and use the same missions, failures and physics.

## Main setup

| Item | Value |
|---|---|
| Small / Large | 5 UAVs, 80 tasks / 10 UAVs, 120 tasks |
| Attack experiment | Random, Balanced and Direct attacks at 40%, 55% and 70% payload loss, 30 seeds each |
| Monte Carlo experiment | Random attack at 55%, 300 seeds |
| Mission | 680 s, 5 m/s travel, tasks released over the first 225 s, a hard deadline for every task |

### Attack strengths

The BDTR paper uses 20%, 30% and 40%. Our main results use **40%, 55% and 70%**. Our simulator adds travel time, staggered task releases and hard deadlines, and we use stronger attacks to stress-test both methods in this setting.

The paper's strengths are tested only in the [paper attack strengths study](studies/paper_attack_strengths/README.md). STAR also wins there, in every case. In Small, 20% and 30% both round to two lost payload slots, so they are the same runs and count as one condition.

## Main results

| Data | Completion % (BDTR / STAR) | Deadline misses (BDTR / STAR) | R_task | R_time | CRI |
|---|---:|---:|---:|---:|---:|
| Monte Carlo Small | 68.24 / 81.24 | 7,596 / 4,477 | 0.728 / 0.893 | 0.869 / 0.873 | 0.798 / 0.883 |
| Monte Carlo Large | 70.99 / 88.74 | 10,441 / 4,054 | 0.757 / 0.974 | 0.801 / 0.786 | 0.779 / 0.880 |
| Attack Small | 65.02 / 75.94 | 7,291 / 4,934 | 0.689 / 0.827 | 0.869 / 0.868 | 0.779 / 0.847 |
| Attack Large | 67.36 / 82.40 | 10,114 / 5,241 | 0.707 / 0.889 | 0.794 / 0.778 | 0.751 / 0.834 |

Completion and deadline misses are the headline metrics. `R_task`, `R_time` and `CRI` are the BDTR paper's Eqs. 5–7. STAR is slightly worse than BDTR on `R_time` in Large. `R_task` can be above 1; the [metrics README](shared/metrics/README.md) explains why, and gives all definitions and tests.

### Against a deadline-aware baseline

| Completion, % | BDTR | Greedy (affected) | Greedy (whole fleet) | STAR |
|---|---:|---:|---:|---:|
| Monte Carlo Small | 68.24 | 72.67 | 82.62 | 81.24 |
| Monte Carlo Large | 70.99 | 77.73 | 89.82 | 88.74 |
| Attack Small | 65.02 | 68.56 | 77.29 | 75.94 |
| Attack Large | 67.36 | 72.36 | 83.10 | 82.40 |

STAR clearly beats BDTR and the affected-only greedy. It does **not** beat the whole-fleet greedy, which is about 1 pp better and plans faster. The gain comes from replanning the whole fleet with deadlines, not from STAR's extra steps. Details: [greedy README](GREEDY/README.md).

NOVEL was built to beat that whole-fleet greedy baseline. On fresh seeds it completes about
0.8 to 1.5 pp more tasks than whole-fleet greedy under every matched trigger; see the
[trigger study](NOVEL/studies/triggers/README.md).

## Studies

Each study is separate from the main results.

| Study | Question |
|---|---|
| [Paper attack strengths](studies/paper_attack_strengths/README.md) | Does STAR also win at the paper's 20/30/40%? |
| [Held-out seeds](studies/heldout_seeds/README.md) | Do the results hold on seeds not used in development? |
| [Harmless failures](studies/trigger_control/README.md) | How much of STAR's gain is replanning rather than recovery? |
| [Deadline-first start](studies/deadline_first_start/README.md) | Does the starting assignment matter? |
| [Periodic replanning](studies/periodic_replanning/README.md) | Does replanning on a timer help? |
| [Do-nothing reference](studies/do_nothing_reference/README.md) | How much does each method gain over not reacting? |
| [Own metrics](studies/own_metrics/README.md) | What do this project's own secondary scores show? |
| [NOVEL trigger study](NOVEL/studies/triggers/README.md) | Does NOVEL beat whole-fleet greedy when both replan on the same triggers? |

## Where things are

- `BDTR/matlab`, `STAR/matlab`: the methods and their runners ([BDTR README](BDTR/matlab/README.md), [STAR README](STAR/matlab/README.md)). Results and plots are in `BDTR/` and `STAR/`.
- `GREEDY/`: the greedy baseline, its results and plots.
- `NOVEL/`: the current method, its results, studies and the equal-compute baselines.
- `shared/`: setup, mission generator, saved missions, metrics and plotting.
- `comparison_plots/`, `comparison_tables/`: BDTR and STAR side by side.
- `demo/`: the interactive demo.
