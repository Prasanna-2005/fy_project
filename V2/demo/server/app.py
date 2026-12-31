"""
Local bridge for the BDTR / STAR 3D demo.

Serves the web UI, accepts a scenario POST, runs MATLAB, and returns the log.
MATLAB Engine for Python is kept warm when it is available. If the Engine
errors or times out on a request, that request falls back to ``matlab -batch``.
"""

from __future__ import annotations

import json
import logging
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path
from typing import Any

from flask import Flask, jsonify, request, send_from_directory

LOGGER = logging.getLogger("demo_server")

DEMO_DIR = Path(__file__).resolve().parents[1]
WEB_DIR = DEMO_DIR / "web"
FRONTEND_DIST = DEMO_DIR / "frontend" / "dist"
MATLAB_DIR = DEMO_DIR / "matlab"
RUNS_DIR = DEMO_DIR / "runs"
DEFAULT_MATLAB = Path(r"C:\Program Files\MATLAB\R2026a\bin\matlab.exe")
HOST = "127.0.0.1"
PORT = 8765
MATLAB_TIMEOUT_SEC = 300
ENGINE_TIMEOUT_SEC = 300
DEMO_T_END_MAX = 250
UI_TIMEOUT_ERROR = "Mission simulation timed out."
UI_FAIL_ERROR = "Mission simulation failed. See the server log for details."

app = Flask(__name__, static_folder=None)

_engine_lock = threading.Lock()
_engine: Any = None
_engine_error: str | None = None
_backend_name = "matlab-batch"


def matlab_executable() -> Path:
    """Return the MATLAB executable path from the environment or the default."""
    env = os.environ.get("MATLAB_EXE")
    if env:
        return Path(env)
    return DEFAULT_MATLAB


def matlab_root() -> Path:
    """Return the MATLAB install root inferred from the executable path."""
    exe = matlab_executable()
    # .../R2026a/bin/matlab.exe -> .../R2026a
    return exe.parent.parent


def prepare_matlab_dll_path() -> None:
    """Put MATLAB runtime folders on PATH so the Engine can load its DLLs."""
    root = matlab_root()
    extras = [
        root / "bin" / "win64",
        root / "bin",
        root / "extern" / "bin" / "win64",
    ]
    current = os.environ.get("PATH", "")
    prefix = os.pathsep.join(str(path) for path in extras if path.is_dir())
    if prefix:
        os.environ["PATH"] = prefix + os.pathsep + current
    if hasattr(os, "add_dll_directory"):
        for path in extras:
            if path.is_dir():
                os.add_dll_directory(str(path))


def force_batch_mode() -> bool:
    """Return True when DEMO_FORCE_BATCH is set to a truthy value."""
    return os.environ.get("DEMO_FORCE_BATCH", "").strip().lower() in {"1", "true", "yes"}


def try_start_engine() -> None:
    """Start a warm MATLAB Engine session when the package is available."""
    global _engine, _engine_error, _backend_name
    if force_batch_mode():
        _engine = None
        _engine_error = "DEMO_FORCE_BATCH is set; using matlab -batch."
        _backend_name = "matlab-batch"
        LOGGER.warning(_engine_error)
        return

    prepare_matlab_dll_path()
    try:
        import matlab.engine  # type: ignore[import-not-found]
    except Exception as exc:  # noqa: BLE001
        _engine_error = (
            "MATLAB Engine for Python is not available for this interpreter "
            f"({sys.version.split()[0]}): {exc}. Falling back to matlab -batch."
        )
        LOGGER.warning(_engine_error)
        _backend_name = "matlab-batch"
        return

    try:
        LOGGER.info("Starting MATLAB Engine (this can take ~20 s on first launch)...")
        eng = matlab.engine.start_matlab()
        eng.addpath(str(MATLAB_DIR), nargout=0)
        _engine = eng
        _backend_name = "matlab-engine"
        _engine_error = None
        LOGGER.info("MATLAB Engine is warm.")
    except Exception as exc:  # noqa: BLE001
        _engine_error = f"MATLAB Engine failed to start: {exc}. Falling back to matlab -batch."
        LOGGER.exception(_engine_error)
        _engine = None
        _backend_name = "matlab-batch"


def run_with_engine(scenario_path: Path, method: str, out_path: Path) -> None:
    """Run demo_run_cli inside the warm MATLAB Engine session, with a timeout."""
    if _engine is None:
        raise RuntimeError("MATLAB Engine is not running.")
    with _engine_lock:
        future = _engine.demo_run_cli(
            str(scenario_path),
            method,
            str(out_path),
            nargout=0,
            background=True,
        )
        try:
            future.result(timeout=ENGINE_TIMEOUT_SEC)
        except Exception:
            try:
                future.cancel()
            except Exception:  # noqa: BLE001
                LOGGER.exception("Failed to cancel the MATLAB Engine call")
            raise


def run_with_batch(scenario_path: Path, method: str, out_path: Path) -> None:
    """Run demo_run_cli in a fresh matlab -batch process."""
    matlab_exe = matlab_executable()
    if not matlab_exe.is_file():
        raise FileNotFoundError(f"MATLAB executable not found: {matlab_exe}")

    matlab_dir = str(MATLAB_DIR).replace("\\", "/")
    scenario = str(scenario_path).replace("\\", "/")
    out = str(out_path).replace("\\", "/")
    method_safe = method.replace("'", "")
    cmd = (
        f"addpath('{matlab_dir}'); "
        f"demo_run_cli('{scenario}', '{method_safe}', '{out}');"
    )
    LOGGER.info("Launching MATLAB -batch for method=%s", method)
    completed = subprocess.run(
        [str(matlab_exe), "-batch", cmd],
        capture_output=True,
        text=True,
        timeout=MATLAB_TIMEOUT_SEC,
        check=False,
    )
    if completed.returncode != 0 or not out_path.is_file():
        detail = (completed.stderr or completed.stdout or "no MATLAB output").strip()
        raise RuntimeError(f"MATLAB run failed (exit {completed.returncode}): {detail}")


def run_matlab(scenario: dict[str, Any], method: str) -> dict[str, Any]:
    """Write the scenario, invoke MATLAB, and return the parsed log."""
    RUNS_DIR.mkdir(parents=True, exist_ok=True)
    stamp = time.strftime("%Y%m%d-%H%M%S")
    work = Path(tempfile.mkdtemp(prefix=f"run-{stamp}-", dir=str(RUNS_DIR)))
    scenario_path = work / "scenario.json"
    out_path = work / "log.json"
    scenario_path.write_text(json.dumps(scenario, indent=2), encoding="utf-8")

    used_engine = False
    if _engine is not None and not force_batch_mode():
        try:
            run_with_engine(scenario_path, method, out_path)
            used_engine = True
        except Exception:  # noqa: BLE001
            LOGGER.exception("MATLAB Engine failed mid-run; falling back to matlab -batch")
            if out_path.exists():
                out_path.unlink()

    if not used_engine:
        run_with_batch(scenario_path, method, out_path)

    log = json.loads(out_path.read_text(encoding="utf-8"))
    latest = RUNS_DIR / "latest_log.json"
    shutil.copyfile(out_path, latest)
    return log


def ui_root() -> Path:
    """Prefer the built React frontend; fall back to the legacy web UI."""
    if (FRONTEND_DIST / "index.html").is_file():
        return FRONTEND_DIST
    return WEB_DIR


@app.get("/")
def index() -> Any:
    """Serve the demo page."""
    return send_from_directory(ui_root(), "index.html")


@app.get("/<path:filename>")
def ui_file(filename: str) -> Any:
    """Serve built frontend assets, with a fallback to the legacy web UI."""
    root = ui_root().resolve()
    candidate = (root / filename).resolve()
    try:
        candidate.relative_to(root)
    except ValueError:
        return ("Not found", 404)
    if candidate.is_file():
        return send_from_directory(root, filename)
    if root == FRONTEND_DIST.resolve():
        return send_from_directory(root, "index.html")
    return ("Not found", 404)


@app.get("/api/status")
def status() -> Any:
    """Report which MATLAB backend is active."""
    return jsonify(
        {
            "backend": _backend_name,
            "engineError": _engine_error,
            "matlab": str(matlab_executable()),
            "python": sys.version.split()[0],
            "forceBatch": force_batch_mode(),
        }
    )


@app.post("/run")
def run_scenario() -> Any:
    """Run MATLAB on the posted scenario and return the replay log."""
    payload = request.get_json(silent=True)
    if not isinstance(payload, dict):
        return jsonify({"error": "Expected a JSON object."}), 400

    scenario = payload.get("scenario", payload)
    method = str(payload.get("method", "both")).lower()
    if method not in {"bdtr", "star", "both"}:
        return jsonify({"error": "method must be bdtr, star, or both."}), 400
    if not isinstance(scenario, dict):
        return jsonify({"error": "scenario must be an object."}), 400
    if not scenario.get("uavs") or not scenario.get("tasks"):
        return jsonify({"error": "Add at least one drone and one task."}), 400

    horizon_error = validate_demo_horizon(scenario)
    if horizon_error:
        return jsonify({"error": horizon_error}), 400

    try:
        log = run_matlab(scenario, method)
    except subprocess.TimeoutExpired:
        LOGGER.exception("Mission simulation timed out")
        return jsonify({"error": UI_TIMEOUT_ERROR}), 504
    except Exception:  # noqa: BLE001
        LOGGER.exception("Run failed")
        return jsonify({"error": UI_FAIL_ERROR}), 500
    return jsonify(log)


def validate_demo_horizon(scenario: dict[str, Any]) -> str | None:
    """Reject demo requests whose times exceed the 250 s cap."""
    t_end = scenario.get("tEnd", DEMO_T_END_MAX)
    try:
        t_end_val = float(t_end)
    except (TypeError, ValueError):
        return "Mission horizon must be a number of seconds."
    if t_end_val > DEMO_T_END_MAX:
        return f"Mission horizon must be {DEMO_T_END_MAX} s or less."

    for i, task in enumerate(scenario.get("tasks") or [], start=1):
        if not isinstance(task, dict):
            continue
        for field, label in (("releaseTime", "release time"), ("deadline", "deadline")):
            if field not in task or task[field] is None:
                continue
            try:
                value = float(task[field])
            except (TypeError, ValueError):
                return f"Task {i} {label} must be a number of seconds."
            if value > DEMO_T_END_MAX:
                return f"Task {i} {label} must be {DEMO_T_END_MAX} s or less."

    fails = scenario.get("capabilityChanges") or scenario.get("payloadFailures") or []
    for fail in fails:
        if not isinstance(fail, dict) or fail.get("changeTime") is None:
            continue
        try:
            change_time = float(fail["changeTime"])
        except (TypeError, ValueError):
            return "Payload failure time must be a number of seconds."
        if change_time > DEMO_T_END_MAX:
            return f"Payload failure time must be {DEMO_T_END_MAX} s or less."
    return None


def main() -> None:
    """Start the MATLAB backend and the local web server."""
    logging.basicConfig(
        level=logging.INFO,
        format="%(asctime)s %(levelname)s %(message)s",
    )
    RUNS_DIR.mkdir(parents=True, exist_ok=True)
    try_start_engine()
    LOGGER.info("Demo UI: http://%s:%s  (backend: %s)", HOST, PORT, _backend_name)
    app.run(host=HOST, port=PORT, debug=False, threaded=True)


if __name__ == "__main__":
    main()
