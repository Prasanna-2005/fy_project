# NOVEL: greedy-seeded replanner with dropping, regret insertion and ruin-and-recreate

Centralised replanner for the UAV swarm task reallocation problem with heterogeneous
payload failures and hard deadlines. It is built to be compared with the whole-fleet
deadline-first greedy baseline in `GREEDY/` on exactly the same simulator.

## Files

| File | Purpose |
|---|---|
| `matlab/novel_plan.m` | The planner. Same call shape as `greedy_plan`: `(uavs, tasks, U, t, cfg, opts)`. |
| `matlab/novel_params.m` | Parameters and on/off switches for each component (ablations). |
| `matlab/novel_sim.m` | Copy of `GREEDY/matlab/greedy_sim.m`. The only change is the planner call (plus an `opts` argument). Same start, releases, failure trigger, deadlines, physics, trace and metrics. |
| `matlab/novel_run_cases.m` | Copy of `studies/common/run_study_cases.m` that also knows `NOVEL` and `GREEDY-FLEET` through `novel_sim`. Same output columns. |
| `matlab/run_novel.m` | Runs the attack and Monte Carlo cases, writes `NOVEL/results/`. |
| `matlab/run_novel_ablations.m` | Switches each component off and compares. |
| `matlab/verify_novel.m` | Checks the engine, the all-off equivalence, determinism and queue validity. |

## How the planner works (plain language)

The simulator calls the planner only when a payload fails (same trigger as greedy).
At that moment the planner sees the current drone positions, the payloads that still
work, and every released task that is not finished. It returns new queues.

0. **Start from greedy.** It first runs the unchanged whole-fleet greedy
   (`greedy_plan(..., true)`). So the new plan starts from the baseline plan.
1. **Regret-2 insertion.** Some tasks are left without a drone (they lost their
   payload, or greedy could not fit them). For each one, the planner finds the best
   and the second-best place to insert it (drone and position). A place is allowed
   only if the task finishes by its deadline and no task that was on time becomes
   late, on a drone that still has the right payload. The task whose best place is
   much better than its second-best is placed first, because it has the most to
   lose if that place is taken. This repeats until nothing more fits.
2. **Dropping (Moore-Hodgson style).** Sometimes a planned task blocks others. The
   planner tries taking out each planned waiting task, then refills the freed room
   with regret insertion (the removed task may go back somewhere else). If the
   result has more on-time tasks, it keeps it. It repeats until no single removal
   helps. A task that cannot be placed anywhere is left unassigned, as in greedy.
3. **Scarce-payload protection.** For each payload type, scarcity = number of
   pending tasks that need it divided by the number of drones that still carry it.
   Each drone gets a scarcity score from the payloads it still carries. When a task
   is inserted, a drone is charged `scarcityWeight` times how much scarcer it is
   than the least scarce drone that could also do the task. So drones with rare
   payloads are saved for tasks that only they can do, and a drone that is the only
   kind able to do a task is never charged.
4. **Ruin-and-recreate search (LNS).** Within a budget, the planner removes k
   planned tasks (k from 2 to 6), chosen at random, by relatedness (close in
   location, deadline or payload type), or among the worst (smallest slack). It
   re-inserts everything with regret insertion. It keeps the new plan only if it is
   better: more on-time tasks, or the same number with more total slack. The random
   choices use a seed made from the run seed and the plan time, so runs repeat.

**Objective:** maximise the number of planned tasks that finish by their deadline.
The final plan is never worse than the greedy start on this internal objective.

**Timing model:** exactly greedy's. Travel and execution are rounded up to the 1 s
tick, a task counts as on time if it finishes by `ceil(deadline) - dt`, the task a
drone is currently executing is locked, and overload slowdown is not predicted.

**Capacity:** `nominalCapacity` (16 Small, 12 Large) is a soft limit in this
simulator: longer queues are allowed, but the active task is slowed by 1/delta.
By default (`capacityMode = 'soft'`) going over the limit adds a penalty to the
insertion cost. `'hard'` forbids growing a queue past the limit, `'off'` ignores it.

**Budget:** by default the LNS stops after a fixed amount of work
(`budgetMode = 'work'`, `timeBudgetMs * workPerMs` queue evaluations), so the same
seed always gives the same plan. A wall-clock limit (`budgetMode = 'time'`) gave
different results on the first call and later calls in MATLAB because of JIT
warm-up. The dropping step has no budget; it stops when no removal helps.

## Run commands (MATLAB, from the `V3` folder)

```matlab
cd('NOVEL/matlab');
verify_novel                 % engine = greedy_sim, all components off = greedy-fleet, deterministic
run_novel                    % NOVEL and GREEDY-FLEET, attack + mc, small + large
run_novel('mc', 'small')     % one part
run_novel_ablations          % MC small + large, first 30 runs
run_novel_ablations('mc', 'large', Inf)
```

From PowerShell:

```powershell
& 'C:\Program Files\MATLAB\R2026a\bin\matlab.exe' -batch "cd('C:/Users/prasanna/Documents/MATLAB/SRC_CODE/V3'); addpath('NOVEL/matlab'); verify_novel"
& 'C:\Program Files\MATLAB\R2026a\bin\matlab.exe' -batch "cd('C:/Users/prasanna/Documents/MATLAB/SRC_CODE/V3'); addpath('NOVEL/matlab'); run_novel"
& 'C:\Program Files\MATLAB\R2026a\bin\matlab.exe' -batch "cd('C:/Users/prasanna/Documents/MATLAB/SRC_CODE/V3'); addpath('NOVEL/matlab'); run_novel_ablations"
```

Outputs: `NOVEL/results/runs_novel_<experiment>_<scenario>.csv` and
`runs_greedy-fleet_<experiment>_<scenario>.csv` (same columns as `GREEDY/results`),
and `NOVEL/results/ablations/`.

Ablation switches in `novel_params`: `useRegret`, `useDrop`, `useScarcity`,
`useLNS`, `capacityMode`. Example: `novel_sim(cfg, 'novel', struct('useDrop', false))`.

## Demo

`novel_sim(cfg, 'novel')` returns the same result struct as `greedy_sim`
(`uavs`, `tasks`, `events`, `metrics`, `solverTimes`, and `trace` when
`cfg.logTrace = true`), with the same event fields. The demo (`demo_run.m`) does not
know a `novel` method yet; adding one means calling `novel_sim` where it calls
`sim`. That change is outside `NOVEL/` and has not been made.

## Status and what is untested

- Checked in MATLAB R2026a on the laptop: `verify_novel` passes (4 missions).
  Smoke test on MC seeds 1001-1005, completion %:
  - Small: greedy-fleet 82.25, NOVEL 83.25 (+1.00 pp; 4 wins, 1 tie, 0 losses).
  - Large: greedy-fleet 89.17, NOVEL 90.50 (+1.33 pp; 4 wins, 1 tie, 0 losses).
- Not run yet: the full 300-seed MC, the attack sets, held-out seeds, statistical
  tests. Five seeds are far too few to claim a win.
- Planning is slower than greedy: median about 45-235 ms per plan versus 4-8 ms
  for greedy in the smoke test, with p95 up to about 600 ms on Large. Most of the
  extra time is the dropping step, which is not budgeted.
- In a 3-seed ablation (MC Small), turning off dropping hurt most; turning off
  regret insertion or the capacity term changed nothing. Treat this as a hint only.
- `workPerMs = 40` is a rough guess and has not been calibrated.
- The internal objective (planned on-time tasks) is not the same as mission
  completion, because later releases and failures change the situation. In Octave
  (indicative only) one seed ended below greedy.
