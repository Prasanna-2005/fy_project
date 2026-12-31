# BDTR vs STAR 3D demo

Browser UI for the final-year project. You set up drones, tasks, and payload failures, choose BDTR, STAR, or both, and press **Run**. MATLAB runs the real simulation and writes a log. The browser only replays that log as a 3D animation with live counters. Allocation and recovery decisions come from MATLAB, not from JavaScript.

The sims are unchanged unless `cfg.logTrace = true`. Logging is off by default. With logging on, BDTR and STAR still produce the same metrics, task outcomes, and events as with logging off.

## What you need

- MATLAB R2026a (`C:\Program Files\MATLAB\R2026a\bin\matlab.exe`, or set `MATLAB_EXE`)
- [uv](https://docs.astral.sh/uv/) to create the private Python 3.12 environment
- Node.js 24 and npm, to install and build the frontend in `V2/demo/frontend/`
- A browser with WebGL. Three.js is bundled with the frontend, so the page does not need a CDN.

Do **not** install demo packages into the global Python. MATLAB R2026a Engine supports Python 3.9–3.13, so the demo uses its own 3.12 venv at `V2/demo/.venv`.

## Install

From the repository root:

```powershell
uv venv --managed-python --python 3.12 V2/demo/.venv
uv pip install --python V2/demo/.venv/Scripts/python.exe -r V2/demo/server/requirements.txt
uv pip install --python V2/demo/.venv/Scripts/python.exe "C:\Program Files\MATLAB\R2026a\extern\engines\python"
```

If the local Engine folder cannot be installed, use the pinned package:

```powershell
uv pip install --python V2/demo/.venv/Scripts/python.exe matlabengine==26.1.1
```

Frontend packages stay inside `V2/demo/frontend/`:

```powershell
cd V2/demo/frontend
npm install
npm run build
```

`start.ps1` builds the frontend automatically if `V2/demo/frontend/dist` is missing.

## Start

```powershell
powershell -File V2\demo\start.ps1
```

Then open [http://127.0.0.1:8765](http://127.0.0.1:8765).

`start.ps1` runs only `V2/demo/.venv`. If that environment is missing, it prints the setup commands and stops. The server keeps one MATLAB Engine session warm. If the Engine errors or times out on a request, that request falls back to `matlab -batch`. Set `DEMO_FORCE_BATCH=1` to skip the Engine.

## How to use

1. **Setup.** Click the ground to add drones or tasks. Click an object to edit payloads, exec time, priority, release, or deadline. Delete from the left panel. Schedule payload failures as “drone X loses payload Y at time T”.
2. **Demo preset.** Turn on **Demo preset**, optionally change the seed, pick a method, and press **Run**. The preset always builds 5 drones and 25 tasks (some released at t = 0) with two payload failures. The same seed rebuilds the same scene.
3. **Method.** BDTR, STAR, or **Both** (split screen, same scenario, shared playback clock).
4. **Saved replay.** **Load replay** plays a log JSON from disk, including `V2/demo/frontend/public/samples/seed7-both.json`, without running a new simulation. The built page can also load that sample from `/samples/seed7-both.json`.
5. **Playback.** Play/pause, step ±5 s, speed 0.5x/1x/2x/4x/8x, timeline scrubber, orbit/zoom. Keyboard: Space play/pause, ←/→ seek, 1–5 speed. Hover a drone to see its queue, or a task to see its payload, deadline, and state. A payload loss draws a red pulse and a persistent badge on that UAV, plus a red mark on the timeline. An amber arc appears when a task is reassigned. In **Both** mode the two maps sit side by side, the setup panel collapses during replay, and each camera fits the map to that pane.
6. **Present.** Press **Present** to hide the setup panel and step through the start, each payload loss, and the final comparison. It uses the loaded run, or the saved seed-7 Both replay if nothing is loaded. For a live run, start the server and press **Run**. If a live run is unavailable, use **Load replay** and open `V2/demo/frontend/public/samples/seed7-both.json`. The page itself still needs to be served, either by `start.ps1` or by `npm run preview` from `V2/demo/frontend` after a build.

Live counters per method: completed, deadline missed, impossible, unfinished, reassignments, mid-mission assignments, recovery assignments, and unassigned. At the end of the horizon the completion percentage is shown. Completion values are the metrics MATLAB returned for that run (`nCompleted`, `nDeadlineMiss`, `nImpossible`, `nUnfinished`, `completionRate`). The demo horizon is capped at 250 s. Impossible is a static feasibility bound: a task not marked impossible can still miss its deadline under contention.

`reallocationCount` is the existing MATLAB metric: it counts events whose trigger is `reactive` or `reactive-preempt`, including midway-release assignments. The demo splits that same event set: **Reassignments** are `reassigned` events with `from>0`, `to>0`, and `from!=to`; **Mid-mission assignments** are `BDTR-MidwayRelease` events. Recovery assignments (`from=0`, `to>0`) and unassigned removals (`from>0`, `to=0`) are counted separately. Those categories add up to `reallocationCount`.

## Log JSON format

`POST /run` with `{ "method": "bdtr"|"star"|"both", "scenario": { ... } }` returns:

```json
{
  "version": 1,
  "method": "both",
  "scenario": {
    "tEnd": 250,
    "dt": 1,
    "nUAV": 5,
    "nTask": 25,
    "capabilities": ["Camera", "Thermal"],
    "uavs": [{ "name": "UAV1", "position": [12, 12, 10], "capabilities": ["Camera", "Thermal"], "speed": 5 }],
    "tasks": [{ "name": "Task1", "location": [30, 40, 8], "requiredCap": "Camera", "execTime": 20, "priority": 2, "deadline": 200, "releaseTime": 0 }],
    "capabilityChanges": [{ "uavIndex": 1, "capability": "Camera", "changeTime": 80 }],
    "initMode": "priority"
  },
  "runs": {
    "bdtr": { "algorithm": "BDTR", "metrics": {}, "impossible": [false], "frames": [], "events": [], "demoCounts": {}, "finalTasks": [] },
    "star": { "algorithm": "STAR", "metrics": {}, "impossible": [false], "frames": [], "events": [], "finalTasks": [] }
  }
}
```

Each **frame** is one simulation tick after movement:

| Field | Meaning |
|---|---|
| `t` | Time (s) |
| `ux`, `uy`, `uz` | Drone positions |
| `us` | Drone state: `idle`, `flying`, `executing` |
| `uq` | Drone queues (1-based task indices) |
| `uc` | Remaining payloads |
| `ua` | Current task index, or 0 |
| `ts` | Raw sim task status |
| `tu` | Assigned drone, or 0 |
| `tv` | Display state: `waiting`, `assigned`, `in_progress`, `done`, `missed`, `impossible` |

Each **event** has `t`, `type`, `task`, `uav`, `from`, `to`, `payload`, `reason`, `text`, and `realloc`. Types: `released`, `assigned`, `reassigned`, `started`, `completed`, `deadline_missed`, `impossible`, `payload_lost`.

Scenario JSON sent from the browser uses the same names as the sim `cfg`: UAV `position` / `capabilities` / `speed`, task `location` / `requiredCap` / `execTime` / `priority` / `releaseTime` / `deadline`, and `capabilityChanges` with `uavIndex`, `capability`, `changeTime`. `demo_build_cfg.m` fills BDTR defaults (`gamma`, `delta`, `nominalCapacity`, travel at 5 m/s).

## Files

| Path | Role |
|---|---|
| `V2/demo/matlab/demo_build_cfg.m` | Scenario JSON → `cfg` |
| `V2/demo/matlab/demo_run.m` | Run algorithm(s) with tracing, build the log |
| `V2/demo/matlab/demo_run_cli.m` | File-in / file-out entry for the Python bridge |
| `V2/demo/matlab/demo_trace_append.m` | Read-only per-tick snapshot |
| `V2/demo/matlab/demo_validate_logging.m` | Logging on vs off metric check |
| `V2/demo/server/app.py` | Flask server |
| `V2/demo/frontend/` | Vite + React frontend source |
| `V2/demo/frontend/dist/` | Built UI served at `/` |
| `V2/demo/frontend/public/samples/seed7-both.json` | Saved seed-7 Both replay for presentation backup |

Opt-in hooks live in `V2/BDTR/matlab/sim.m` and `V2/STAR/matlab/sim.m`. They only run when `cfg.logTrace` is true.

## Validation

```matlab
cd V2/demo/matlab
demo_validate_logging
demo_validate_counters
```

`demo_validate_logging` runs Monte Carlo Small/Large seed 1001 and Attack Small/Large seed 1 (Random, 0.55) for BDTR and STAR, logging off vs on, and compares every deterministic metric plus task outcomes and events. STAR solver wall-clock fields (`solver_ms_*`) are skipped because they vary from run to run even with logging off.

`demo_validate_counters` checks that the replay log counters match MATLAB metrics on the seed-7 demo preset, and that reassignments, mid-mission assignments, recovery assignments, and unassigned removals add up to `reallocationCount`.

## Limitations

- The demo must be started with `V2/demo/.venv` (Python 3.12). Global Python 3.14 cannot load the R2026a MATLAB Engine.
- If the Engine is unavailable, each run starts `matlab -batch`, which is slower.
- The browser never re-simulates. If a live run is unavailable, **Load replay** can play `V2/demo/frontend/public/samples/seed7-both.json` or another saved log JSON.
- Impossible-task colouring uses the shared data-only classifier, which is an optimistic bound (see the BDTR/STAR READMEs).
