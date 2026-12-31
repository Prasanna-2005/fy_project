import { DemoScene } from "./scene.js";
import { buildPreset, emptyScenario, CAPABILITIES } from "./preset.js";
import { eventIconSvg, quadcopterSvg } from "./icons.js";

const state = {
  scenario: emptyScenario(),
  tool: "drone",
  selected: null,
  presetOn: false,
  log: null,
  playing: false,
  speed: 4,
  time: 0,
  lastTs: 0,
  method: "both",
  backend: "matlab-batch",
  feedKeys: new Set(),
  feedDirty: true,
};

const canvasA = document.getElementById("canvasA");
const canvasB = document.getElementById("canvasB");
const sceneA = new DemoScene(canvasA);
const sceneB = new DemoScene(canvasB);

const els = {
  presetToggle: document.getElementById("presetToggle"),
  seedInput: document.getElementById("seedInput"),
  methodSelect: document.getElementById("methodSelect"),
  runBtn: document.getElementById("runBtn"),
  loadReplayBtn: document.getElementById("loadReplayBtn"),
  replayFile: document.getElementById("replayFile"),
  resetBtn: document.getElementById("resetBtn"),
  setupHint: document.getElementById("setupHint"),
  editorEmpty: document.getElementById("editorEmpty"),
  editorForm: document.getElementById("editorForm"),
  deleteBtn: document.getElementById("deleteBtn"),
  failUav: document.getElementById("failUav"),
  failCap: document.getElementById("failCap"),
  failTime: document.getElementById("failTime"),
  addFailBtn: document.getElementById("addFailBtn"),
  failList: document.getElementById("failList"),
  stage: document.getElementById("stage"),
  viewB: document.getElementById("viewB"),
  labelA: document.getElementById("labelA"),
  labelB: document.getElementById("labelB"),
  hoverCard: document.getElementById("hoverCard"),
  spinner: document.getElementById("spinner"),
  spinnerText: document.getElementById("spinnerText"),
  counterGrid: document.getElementById("counterGrid"),
  completionBox: document.getElementById("completionBox"),
  playBtn: document.getElementById("playBtn"),
  pauseBtn: document.getElementById("pauseBtn"),
  speedSlider: document.getElementById("speedSlider"),
  speedVal: document.getElementById("speedVal"),
  timeSlider: document.getElementById("timeSlider"),
  timeVal: document.getElementById("timeVal"),
  eventFeed: document.getElementById("eventFeed"),
  statusLine: document.getElementById("statusLine"),
};

init();

function init() {
  bindUi();
  refreshSetup();
  fetch("/api/status")
    .then((r) => r.json())
    .then((s) => {
      state.backend = s.backend;
      if (s.backend === "matlab-engine") {
        els.statusLine.textContent = "Ready";
      } else {
        els.statusLine.textContent = "Ready (slow mode)";
      }
    })
    .catch(() => {
      els.statusLine.textContent = "Mission server unavailable. Open the demo using its start script.";
    });
  requestAnimationFrame(loop);
  window.addEventListener("resize", () => {
    sceneA.resize();
    sceneB.resize();
  });
}

function bindUi() {
  document.querySelectorAll("[data-tool]").forEach((btn) => {
    btn.addEventListener("click", () => {
      state.tool = btn.getAttribute("data-tool");
      document.querySelectorAll("[data-tool]").forEach((b) => b.classList.toggle("active", b === btn));
    });
  });

  els.presetToggle.addEventListener("change", () => {
    state.presetOn = els.presetToggle.checked;
    if (state.presetOn) applyPreset();
    else {
      state.scenario = emptyScenario();
      state.selected = null;
      exitPlayback();
      refreshSetup();
    }
  });
  els.seedInput.addEventListener("change", () => {
    if (state.presetOn) applyPreset();
  });
  els.methodSelect.addEventListener("change", () => {
    state.method = els.methodSelect.value;
  });
  els.runBtn.addEventListener("click", runSimulation);
  els.loadReplayBtn.addEventListener("click", () => els.replayFile.click());
  els.replayFile.addEventListener("change", loadSavedReplay);
  els.resetBtn.addEventListener("click", () => {
    els.presetToggle.checked = false;
    state.presetOn = false;
    state.scenario = emptyScenario();
    state.selected = null;
    exitPlayback();
    refreshSetup();
  });
  els.deleteBtn.addEventListener("click", deleteSelected);
  els.addFailBtn.addEventListener("click", addFailure);
  els.playBtn.addEventListener("click", () => {
    state.playing = true;
    state.lastTs = 0;
  });
  els.pauseBtn.addEventListener("click", () => {
    state.playing = false;
  });
  els.speedSlider.addEventListener("input", () => {
    state.speed = Number(els.speedSlider.value);
    els.speedVal.textContent = `${state.speed.toFixed(1)}x`;
  });
  els.timeSlider.addEventListener("input", () => {
    state.time = Number(els.timeSlider.value);
    state.playing = false;
    drawPlayback();
  });
  document.querySelectorAll("#feedFilters input").forEach((box) => {
    box.addEventListener("change", () => {
      state.feedDirty = true;
      if (state.log) updateFeed(state.time);
    });
  });

  canvasA.addEventListener("click", (ev) => onCanvasClick(ev, sceneA));
  canvasA.addEventListener("mousemove", (ev) => onHover(ev, sceneA, "A"));
  canvasB.addEventListener("mousemove", (ev) => onHover(ev, sceneB, "B"));
  canvasA.addEventListener("mouseleave", hideHover);
  canvasB.addEventListener("mouseleave", hideHover);
}

function applyPreset() {
  const seed = Number(els.seedInput.value) || 1;
  state.scenario = buildPreset(seed);
  state.selected = null;
  exitPlayback();
  refreshSetup();
  els.statusLine.textContent = `Preset seed ${seed}: ${state.scenario.uavs.length} drones, ${state.scenario.tasks.length} tasks. Pick a method and press Run.`;
}

function refreshSetup() {
  const locked = state.presetOn;
  document.getElementById("toolRow").style.opacity = locked ? "0.45" : "1";
  els.addFailBtn.disabled = locked;
  sceneA.showSetup(state.scenario, state.selected);
  sceneB.showSetup(state.scenario, state.selected);
  sceneA.setSelected(state.selected);
  sceneB.setSelected(state.selected);
  els.labelA.textContent = "Setup";
  els.stage.classList.remove("split");
  els.stage.classList.add("single");
  els.viewB.classList.add("hidden");
  sceneA.resize();
  sceneB.resize();
  fillFailSelectors();
  renderFailList();
  renderEditor();
  renderIdleCounters();
}

function fillFailSelectors() {
  els.failUav.innerHTML = state.scenario.uavs
    .map((u, i) => `<option value="${i + 1}">${i + 1}: ${u.name}</option>`)
    .join("");
  const caps = new Set();
  state.scenario.uavs.forEach((u) => (u.capabilities || []).forEach((c) => caps.add(c)));
  const list = caps.size ? [...caps] : CAPABILITIES;
  els.failCap.innerHTML = list.map((c) => `<option value="${c}">${c}</option>`).join("");
}

function renderFailList() {
  const fails = state.scenario.payloadFailures || [];
  els.failList.innerHTML = fails
    .map(
      (f, i) =>
        `<li><span>Drone ${f.uavIndex} loses ${f.capability} at t=${f.changeTime}s</span>` +
        (state.presetOn ? "" : `<button data-fail="${i}">×</button>`) +
        `</li>`,
    )
    .join("");
  els.failList.querySelectorAll("button[data-fail]").forEach((btn) => {
    btn.addEventListener("click", () => {
      const idx = Number(btn.getAttribute("data-fail"));
      state.scenario.payloadFailures.splice(idx, 1);
      state.scenario.capabilityChanges = state.scenario.payloadFailures;
      renderFailList();
    });
  });
}

function renderEditor() {
  if (!state.selected || state.presetOn) {
    els.editorForm.classList.add("hidden");
    els.deleteBtn.classList.add("hidden");
    els.editorEmpty.classList.remove("hidden");
    els.editorEmpty.textContent = state.presetOn
      ? "Preset is locked. Turn it off to edit the scene."
      : "Nothing selected.";
    return;
  }
  els.editorEmpty.classList.add("hidden");
  els.editorForm.classList.remove("hidden");
  els.deleteBtn.classList.remove("hidden");
  if (state.selected.kind === "drone") {
    const u = state.scenario.uavs[state.selected.index];
    els.editorForm.innerHTML = `
      <label><span>Name</span> <input id="edName" value="${u.name}" /></label>
      <label><span>X</span> <input id="edX" type="number" step="0.1" value="${u.position[0]}" /></label>
      <label><span>Y</span> <input id="edY" type="number" step="0.1" value="${u.position[1]}" /></label>
      <label><span>Z</span> <input id="edZ" type="number" step="0.1" value="${u.position[2]}" /></label>
      <div class="caps">${CAPABILITIES.map(
        (c) =>
          `<label><input type="checkbox" data-cap="${c}" ${u.capabilities.includes(c) ? "checked" : ""}/> ${c}</label>`,
      ).join("")}</div>
      <button type="button" id="edSave">Save</button>`;
  } else {
    const t = state.scenario.tasks[state.selected.index];
    els.editorForm.innerHTML = `
      <label><span>Name</span> <input id="edName" value="${t.name}" /></label>
      <label><span>Payload</span>
        <select id="edCap">${CAPABILITIES.map(
          (c) => `<option ${t.requiredCap === c ? "selected" : ""}>${c}</option>`,
        ).join("")}</select>
      </label>
      <label><span>Exec (s)</span> <input id="edExec" type="number" value="${t.execTime}" /></label>
      <label><span>Priority</span> <input id="edPri" type="number" min="1" max="3" value="${t.priority}" /></label>
      <label><span>Release (s)</span> <input id="edRel" type="number" min="0" max="250" value="${t.releaseTime}" /></label>
      <label><span>Deadline (s)</span> <input id="edDl" type="number" min="0" max="250" value="${t.deadline}" /></label>
      <button type="button" id="edSave">Save</button>`;
  }
  document.getElementById("edSave").addEventListener("click", saveEditor);
}

function saveEditor() {
  if (!state.selected) return;
  if (state.selected.kind === "drone") {
    const u = state.scenario.uavs[state.selected.index];
    u.name = document.getElementById("edName").value || u.name;
    u.position = [
      Number(document.getElementById("edX").value),
      Number(document.getElementById("edY").value),
      Number(document.getElementById("edZ").value),
    ];
    u.capabilities = [...els.editorForm.querySelectorAll("input[data-cap]:checked")].map((n) =>
      n.getAttribute("data-cap"),
    );
    if (!u.capabilities.length) u.capabilities = ["Camera"];
  } else {
    const t = state.scenario.tasks[state.selected.index];
    t.name = document.getElementById("edName").value || t.name;
    t.requiredCap = document.getElementById("edCap").value;
    t.execTime = Number(document.getElementById("edExec").value);
    t.priority = Number(document.getElementById("edPri").value);
    t.releaseTime = clamp(Number(document.getElementById("edRel").value), 0, 250);
    t.deadline = clamp(Number(document.getElementById("edDl").value), 0, 250);
  }
  refreshSetup();
}

function deleteSelected() {
  if (!state.selected || state.presetOn) return;
  if (state.selected.kind === "drone") {
    const idx = state.selected.index;
    state.scenario.uavs.splice(idx, 1);
    state.scenario.payloadFailures = (state.scenario.payloadFailures || [])
      .filter((f) => f.uavIndex !== idx + 1)
      .map((f) => ({ ...f, uavIndex: f.uavIndex > idx + 1 ? f.uavIndex - 1 : f.uavIndex }));
    state.scenario.capabilityChanges = state.scenario.payloadFailures;
  } else {
    state.scenario.tasks.splice(state.selected.index, 1);
  }
  state.selected = null;
  refreshSetup();
}

function addFailure() {
  if (state.presetOn || !state.scenario.uavs.length) return;
  const fail = {
    uavIndex: Number(els.failUav.value),
    capability: els.failCap.value,
    changeTime: clamp(Number(els.failTime.value), 0, 250),
  };
  state.scenario.payloadFailures.push(fail);
  state.scenario.capabilityChanges = state.scenario.payloadFailures;
  renderFailList();
}

function onCanvasClick(ev, scene) {
  if (state.log || state.presetOn) return;
  const hit = scene.pick(ev);
  if (!hit) return;
  if (hit.kind === "drone" || hit.kind === "task") {
    state.selected = { kind: hit.kind, index: hit.index };
    state.tool = "select";
    refreshSetup();
    return;
  }
  if (hit.kind !== "ground" || !hit.point) return;
  const x = clamp(hit.point.x, 4, 96);
  const y = clamp(hit.point.z, 4, 96);
  if (state.tool === "drone") {
    const i = state.scenario.uavs.length + 1;
    state.scenario.uavs.push({
      name: `UAV${i}`,
      position: [round1(x), round1(y), 10],
      capabilities: ["Camera", "Thermal"],
      speed: 5,
    });
  } else if (state.tool === "task") {
    const i = state.scenario.tasks.length + 1;
    state.scenario.tasks.push({
      name: `Task${i}`,
      location: [round1(x), round1(y), 8],
      requiredCap: i % 2 ? "Camera" : "Thermal",
      execTime: 20,
      priority: 2,
      releaseTime: 0,
      deadline: 220,
    });
  }
  refreshSetup();
}

function onHover(ev, scene, which) {
  const hit = scene.hoverActor(ev);
  scene.setHover(hit);
  if (!hit) {
    hideHover();
    return;
  }
  const card = els.hoverCard;
  const scenario = state.log ? state.scenarioFromLog() : state.scenario;
  if (hit.kind === "drone") {
    const idx = hit.index;
    const uav = scenario.uavs[idx];
    let queue = [];
    let caps = uav.capabilities;
    let st = "setup";
    if (state.log) {
      const run = currentRun(which);
      const frame = frameAt(run, state.time);
      queue = asArray(frame.uq[idx]);
      caps = asArray(frame.uc[idx]);
      st = frame.us[idx];
    }
    const capList = asArray(caps);
    const qtxt = queue.length ? queue.map((q) => `T${q}`).join(" → ") : "(empty)";
    card.innerHTML = `<b>${uav.name}</b><br>State: ${st}<br>Payloads: ${capList.join(", ") || "none"}<br>Queue: ${qtxt}`;
  } else {
    const task = scenario.tasks[hit.index];
    let vis = "setup";
    let assigned = 0;
    if (state.log) {
      const run = currentRun(which);
      const frame = frameAt(run, state.time);
      vis = frame.tv[hit.index] || vis;
      assigned = frame.tu[hit.index] || 0;
    }
    const impossibleNote =
      vis === "impossible"
        ? "<br>Static feasibility bound: may still miss its deadline under contention"
        : "";
    card.innerHTML =
      `<b>${task.name}</b><br>Payload: ${task.requiredCap}<br>Release: ${task.releaseTime}s · Deadline: ${task.deadline}s` +
      `<br>State: ${vis}${assigned ? ` · UAV-${assigned}` : ""}${impossibleNote}`;
  }
  card.classList.remove("hidden");
  card.style.left = `${ev.clientX - els.stage.parentElement.getBoundingClientRect().left + 12}px`;
  card.style.top = `${ev.clientY - els.stage.parentElement.getBoundingClientRect().top + 12}px`;
}

function hideHover() {
  sceneA.setHover(null);
  sceneB.setHover(null);
  els.hoverCard.classList.add("hidden");
}

async function loadSavedReplay() {
  const file = els.replayFile.files && els.replayFile.files[0];
  els.replayFile.value = "";
  if (!file) return;
  try {
    const text = await file.text();
    const data = JSON.parse(text);
    if (!data || !data.runs || !data.scenario) {
      throw new Error("Saved replay is missing scenario or runs.");
    }
    state.log = normalizeLog(data);
    state.scenario = {
      ...state.scenario,
      ...data.scenario,
      payloadFailures: data.scenario.capabilityChanges || data.scenario.payloadFailures || [],
    };
    enterPlayback();
    els.statusLine.textContent = "Replaying saved mission";
  } catch (err) {
    els.statusLine.textContent = String(err.message || err);
  }
}

async function runSimulation() {
  if (!state.scenario.uavs.length || !state.scenario.tasks.length) {
    els.statusLine.textContent = "Add at least one drone and one task, or turn on the demo preset.";
    return;
  }
  state.method = els.methodSelect.value;
  const payload = {
    method: state.method,
    scenario: {
      ...state.scenario,
      capabilityChanges: state.scenario.payloadFailures || state.scenario.capabilityChanges || [],
    },
  };
  hideHover();
  els.spinner.classList.remove("hidden");
  els.spinnerText.textContent = "Running mission simulation…";
  els.runBtn.disabled = true;
  try {
    const res = await fetch("/run", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload),
    });
    const data = await res.json();
    if (!res.ok) throw new Error(data.error || "Run failed");
    state.log = normalizeLog(data);
    enterPlayback();
  } catch (err) {
    els.statusLine.textContent = String(err.message || err);
  } finally {
    els.spinner.classList.add("hidden");
    els.runBtn.disabled = false;
  }
}

function enterPlayback() {
  hideHover();
  const both = Boolean(state.log.runs.bdtr && state.log.runs.star);
  els.stage.classList.toggle("split", both);
  els.stage.classList.toggle("single", !both);
  els.viewB.classList.toggle("hidden", !both);
  els.labelA.textContent = state.log.runs.bdtr ? "BDTR" : "STAR";
  els.labelB.textContent = "STAR";
  sceneA.resize();
  sceneB.resize();
  const tEnd = state.log.scenario.tEnd;
  els.timeSlider.disabled = false;
  els.timeSlider.max = String(tEnd);
  els.playBtn.disabled = false;
  els.pauseBtn.disabled = false;
  state.time = 0;
  state.playing = true;
  state.lastTs = 0;
  state.feedDirty = true;
  els.statusLine.textContent = "Replaying mission";
  document.querySelectorAll(".feed-method").forEach((el) => {
    el.classList.toggle("hidden", !both);
  });
  drawPlayback();
}

function exitPlayback() {
  state.log = null;
  state.playing = false;
  els.playBtn.disabled = true;
  els.pauseBtn.disabled = true;
  els.timeSlider.disabled = true;
  els.completionBox.classList.add("hidden");
  els.eventFeed.innerHTML = "";
  state.feedKeys = new Set();
  const marks = document.getElementById("timeMarks");
  if (marks) marks.replaceChildren();
}

function loop(ts) {
  if (state.playing && state.log) {
    if (!state.lastTs) state.lastTs = ts;
    const dt = (ts - state.lastTs) / 1000;
    state.lastTs = ts;
    state.time = Math.min(state.log.scenario.tEnd, state.time + dt * state.speed);
    if (state.time >= state.log.scenario.tEnd) state.playing = false;
    drawPlayback();
  } else {
    state.lastTs = 0;
    if (!state.log) {
      sceneA.render();
    } else {
      sceneA.render();
      if (state.log.runs.bdtr && state.log.runs.star) {
        sceneB.copyCameraFrom(sceneA);
        sceneB.render();
      }
    }
  }
  requestAnimationFrame(loop);
}

function drawPlayback() {
  if (!state.log) return;
  const t = state.time;
  els.timeSlider.value = String(t);
  els.timeVal.textContent = `t = ${t.toFixed(1)} s`;

  const nowMs = performance.now();
  if (state.log.runs.bdtr && state.log.runs.star) {
    paintRun(sceneA, state.log.runs.bdtr, t, nowMs);
    paintRun(sceneB, state.log.runs.star, t, nowMs);
    sceneB.copyCameraFrom(sceneA);
    sceneA.render();
    sceneB.render();
  } else {
    const run = state.log.runs.bdtr || state.log.runs.star;
    paintRun(sceneA, run, t, nowMs);
    sceneA.render();
  }
  updateCounters(t);
  updateFeed(t);
  renderTimeMarks(t);
}

function paintRun(scene, run, t, nowMs) {
  const frames = run.frames;
  const { a, b, alpha } = bracket(frames, t);
  scene.showFrame(state.scenarioFromLog(), frames[a], frames[b], alpha, nowMs, {
    taskVisuals: taskVisualsAt(run, state.scenarioFromLog(), t),
    droneVisuals: droneVisualsAt(run, state.scenarioFromLog(), t),
  });
  scene.clearArrows();
  for (const ev of run.events) {
    if (ev.t > t) break;
    if (ev.type === "reassigned" && ev.from > 0 && ev.to > 0 && t - ev.t < 4) {
      const fa = frames[a];
      scene.addArrow(
        [numAt(fa.ux, ev.from - 1), numAt(fa.uy, ev.from - 1), numAt(fa.uz, ev.from - 1)],
        [numAt(fa.ux, ev.to - 1), numAt(fa.uy, ev.to - 1), numAt(fa.uz, ev.to - 1)],
      );
    }
  }
}

function updateCounters(t) {
  const cards = [];
  const finished = t >= state.log.scenario.tEnd - 1e-6;
  const completionLines = [];
  for (const key of ["bdtr", "star"]) {
    const run = state.log.runs[key];
    if (!run) continue;
    const live = liveCounts(run, t, finished);
    cards.push(`
      <div class="counter-card">
        <h3>${run.algorithm}</h3>
        <div class="nums">
          <div>Completed<b>${live.completed}</b></div>
          <div>Deadline missed<b>${live.missed}</b></div>
          <div title="Static feasibility bound: may still miss its deadline under contention">Impossible<b>${live.impossible}</b></div>
          <div>Unfinished<b>${live.unfinished}</b></div>
          <div>Reassignments<b>${live.reassignments}</b></div>
          <div>Mid-mission assignments<b>${live.midMission}</b></div>
          <div>Recovery assignments<b>${live.recoveryAssign}</b></div>
          <div>Unassigned<b>${live.unassigned}</b></div>
        </div>
      </div>`);
    if (finished) {
      const pct = (100 * run.metrics.completionRate).toFixed(1);
      completionLines.push(`${run.algorithm}: ${pct}% completion`);
    }
  }
  els.counterGrid.innerHTML = cards.join("");
  if (finished) {
    els.completionBox.classList.remove("hidden");
    els.completionBox.textContent = completionLines.join(" · ");
  } else {
    els.completionBox.classList.add("hidden");
  }
}

function liveCounts(run, t, finished) {
  const split = splitReallocCounts(run, finished ? Number.POSITIVE_INFINITY : t);
  if (finished) {
    return {
      completed: run.metrics.nCompleted,
      missed: run.metrics.nDeadlineMiss,
      impossible: run.metrics.nImpossible,
      unfinished: run.metrics.nUnfinished ?? 0,
      ...split,
    };
  }
  const frames = run.frames;
  const { a } = bracket(frames, t);
  const frame = frames[a];
  let completed = 0;
  let missed = 0;
  let impossible = 0;
  let unfinished = 0;
  const nT = frame.ts.length;
  for (let j = 0; j < nT; j += 1) {
    const st = frame.ts[j];
    const vis = frame.tv[j];
    if (st === "complete") completed += 1;
    else if (st === "failed" && vis === "missed") missed += 1;
    else if (vis === "impossible") impossible += 1;
    else unfinished += 1;
  }
  return { completed, missed, impossible, unfinished, ...split };
}

function splitReallocCounts(run, t) {
  let reassignments = 0;
  let midMission = 0;
  let recoveryAssign = 0;
  let unassigned = 0;
  for (const ev of run.events) {
    if (ev.t > t) break;
    if (!ev.realloc) continue;
    if (ev.reason === "BDTR-MidwayRelease") midMission += 1;
    else if (ev.type === "reassigned" && ev.from > 0 && ev.to > 0 && ev.from !== ev.to) reassignments += 1;
    else if ((ev.from || 0) === 0 && (ev.to || 0) > 0) recoveryAssign += 1;
    else if ((ev.from || 0) > 0 && (ev.to || 0) === 0) unassigned += 1;
  }
  return { reassignments, midMission, recoveryAssign, unassigned };
}

function eventCategory(ev) {
  if (ev.type === "released" && (ev.reason === "BDTR-MidwayRelease" || ev.t > 0)) return "midway";
  if (ev.type === "started") return "assigned";
  return ev.type;
}

function feedFilters() {
  const cats = new Set(
    [...document.querySelectorAll("#feedFilters input[data-feed-cat]:checked")].map((n) =>
      n.getAttribute("data-feed-cat"),
    ),
  );
  const methods = new Set(
    [...document.querySelectorAll("#feedFilters input[data-feed-method]:checked")].map((n) =>
      n.getAttribute("data-feed-method"),
    ),
  );
  return { cats, methods };
}

function eventUav(ev) {
  if (ev.uav > 0) return ev.uav;
  if (ev.to > 0) return ev.to;
  if (ev.from > 0) return ev.from;
  return 0;
}

function eventMessage(ev) {
  if (ev.type === "payload_lost") return `lost ${ev.payload || "payload"}`;
  if (ev.type === "released") return `T${ev.task} released`;
  if (ev.type === "assigned") return `T${ev.task} assigned`;
  if (ev.type === "started") return `T${ev.task} started`;
  if (ev.type === "reassigned") {
    if (ev.from > 0 && ev.to > 0) return `T${ev.task} UAV-${ev.from} → UAV-${ev.to}`;
    if (ev.to > 0) return `T${ev.task} assigned`;
    return `T${ev.task} unassigned`;
  }
  if (ev.type === "completed") return `T${ev.task} completed`;
  if (ev.type === "deadline_missed") return `T${ev.task} missed deadline`;
  if (ev.type === "impossible") return `T${ev.task} impossible`;
  return ev.type;
}

function feedKey(method, ev, idx) {
  return `${method}|${ev.t}|${ev.type}|${ev.task}|${ev.uav}|${ev.from}|${ev.to}|${idx}`;
}

function updateFeed(t) {
  const both = Boolean(state.log.runs.bdtr && state.log.runs.star);
  const { cats, methods } = feedFilters();
  if (state.feedDirty) {
    els.eventFeed.innerHTML = "";
    state.feedKeys = new Set();
    state.feedDirty = false;
  }
  [...els.eventFeed.children].forEach((li) => {
    if (Number(li.dataset.t) > t) {
      state.feedKeys.delete(li.dataset.key);
      li.remove();
    }
  });
  const pending = [];
  for (const key of ["bdtr", "star"]) {
    const run = state.log.runs[key];
    if (!run || (both && !methods.has(key))) continue;
    run.events.forEach((ev, idx) => {
      if (ev.t > t) return;
      const cat = eventCategory(ev);
      if (!cats.has(cat) && !(cat === "started" && cats.has("assigned"))) return;
      if (ev.type === "started" && !cats.has("assigned")) return;
      const id = feedKey(key, ev, idx);
      if (state.feedKeys.has(id)) return;
      pending.push({ key, run, ev, idx, id, cat });
    });
  }
  pending.sort((a, b) => a.ev.t - b.ev.t || a.key.localeCompare(b.key));
  for (const item of pending) {
    const li = document.createElement("li");
    const uav = eventUav(item.ev);
    const method = both ? `<span class="feed-method-tag">${item.run.algorithm}</span>` : "";
    const drone = uav
      ? `<span class="feed-uav">${quadcopterSvg()} UAV-${uav}</span>`
      : `<span class="feed-uav muted">Mission</span>`;
    li.className = `feed-item cat-${item.cat}`;
    li.dataset.t = String(item.ev.t);
    li.dataset.key = item.id;
    li.innerHTML =
      `<span class="feed-time">${item.ev.t.toFixed(1)}s</span>` +
      `<span class="feed-badge">${eventIconSvg(item.ev.type === "started" ? "assigned" : item.cat === "midway" ? "released" : item.ev.type)}</span>` +
      drone +
      method +
      `<span class="feed-msg">${eventMessage(item.ev)}</span>`;
    li.addEventListener("click", () => {
      state.time = item.ev.t;
      state.playing = false;
      drawPlayback();
    });
    els.eventFeed.appendChild(li);
    state.feedKeys.add(item.id);
  }
  if (pending.length) els.eventFeed.scrollTop = els.eventFeed.scrollHeight;
}

function renderIdleCounters() {
  els.counterGrid.innerHTML = `
    <div class="counter-card"><h3>BDTR</h3><div class="nums">
      <div>Completed<b>0</b></div><div>Deadline missed<b>0</b></div>
      <div title="Static feasibility bound: may still miss its deadline under contention">Impossible<b>0</b></div>
      <div>Unfinished<b>0</b></div><div>Reassignments<b>0</b></div>
      <div>Mid-mission assignments<b>0</b></div><div>Recovery assignments<b>0</b></div>
      <div>Unassigned<b>0</b></div>
    </div></div>
    <div class="counter-card"><h3>STAR</h3><div class="nums">
      <div>Completed<b>0</b></div><div>Deadline missed<b>0</b></div>
      <div title="Static feasibility bound: may still miss its deadline under contention">Impossible<b>0</b></div>
      <div>Unfinished<b>0</b></div><div>Reassignments<b>0</b></div>
      <div>Mid-mission assignments<b>0</b></div><div>Recovery assignments<b>0</b></div>
      <div>Unassigned<b>0</b></div>
    </div></div>`;
}

function currentRun(which) {
  if (state.log.runs.bdtr && state.log.runs.star) {
    return which === "B" ? state.log.runs.star : state.log.runs.bdtr;
  }
  return state.log.runs.bdtr || state.log.runs.star;
}

function droneVisualsAt(run, scenario, t) {
  return scenario.uavs.map((_, i) => {
    const lost = [];
    let pulsing = false;
    for (const ev of run.events) {
      if (ev.t > t) break;
      if (ev.type !== "payload_lost" || ev.uav !== i + 1) continue;
      if (ev.payload && !lost.includes(ev.payload)) lost.push(ev.payload);
      if (t - ev.t <= 10) pulsing = true;
    }
    return { lost, pulsing };
  });
}

function renderTimeMarks(t) {
  const host = document.getElementById("timeMarks");
  if (!host || !state.log) return;
  const tEnd = state.log.scenario.tEnd || 1;
  const marks = [];
  for (const key of ["bdtr", "star"]) {
    const run = state.log.runs[key];
    if (!run) continue;
    for (const ev of run.events) {
      if (ev.type !== "payload_lost" || ev.t > t) continue;
      marks.push({
        t: ev.t,
        uav: ev.uav,
        payload: ev.payload || "payload",
        method: (run.algorithm || key).toUpperCase(),
      });
    }
  }
  host.replaceChildren();
  marks.forEach((mark, idx) => {
    const btn = document.createElement("button");
    btn.type = "button";
    btn.className = "time-mark";
    btn.style.left = `${(mark.t / tEnd) * 100}%`;
    btn.title = `${mark.method}: UAV-${mark.uav} lost ${mark.payload} at t=${mark.t}s`;
    btn.addEventListener("click", (ev) => {
      ev.preventDefault();
      ev.stopPropagation();
      state.time = mark.t;
      state.playing = false;
      drawPlayback();
    });
    if (idx && Math.abs(marks[idx - 1].t - mark.t) < 0.05 && marks[idx - 1].uav === mark.uav) {
      btn.style.top = "10px";
    }
    host.appendChild(btn);
  });
}

function taskVisualsAt(run, scenario, t) {
  const started = {};
  const releasedAt = {};
  const reassignedAt = {};
  for (const ev of run.events) {
    if (ev.t > t) break;
    if (ev.type === "started") started[ev.task] = ev.t;
    if (ev.type === "released") releasedAt[ev.task] = ev.t;
    if (ev.type === "reassigned") reassignedAt[ev.task] = ev.t;
  }
  return scenario.tasks.map((task, j) => {
    const id = j + 1;
    const startT = started[id];
    const exec = Number(task.execTime) || 1;
    return {
      midway:
        releasedAt[id] != null && (task.releaseTime || 0) > 0 && t - releasedAt[id] < 2.5,
      reassigned: reassignedAt[id] != null && t - reassignedAt[id] < 4,
      progress: startT == null ? 0 : Math.max(0, Math.min(1, (t - startT) / exec)),
    };
  });
}

function frameAt(run, t) {
  const { a } = bracket(run.frames, t);
  return run.frames[a];
}

function bracket(frames, t) {
  if (!frames.length) return { a: 0, b: 0, alpha: 0 };
  if (t <= frames[0].t) return { a: 0, b: 0, alpha: 0 };
  const last = frames.length - 1;
  if (t >= frames[last].t) return { a: last, b: last, alpha: 0 };
  let lo = 0;
  let hi = last;
  while (lo < hi - 1) {
    const mid = Math.floor((lo + hi) / 2);
    if (frames[mid].t <= t) lo = mid;
    else hi = mid;
  }
  const span = frames[hi].t - frames[lo].t || 1;
  return { a: lo, b: hi, alpha: (t - frames[lo].t) / span };
}

state.scenarioFromLog = function scenarioFromLog() {
  if (!state.log) return state.scenario;
  const s = state.log.scenario;
  return {
    uavs: s.uavs,
    tasks: s.tasks.map((tk) => ({
      ...tk,
      location: tk.location,
    })),
  };
};

function asArray(v) {
  if (v == null) return [];
  return Array.isArray(v) ? v : [v];
}

function normalizeLog(log) {
  for (const key of ["bdtr", "star"]) {
    const run = log.runs[key];
    if (!run) continue;
    run.frames = asArray(run.frames);
    run.events = asArray(run.events);
    run.impossible = asArray(run.impossible);
    for (const fr of run.frames) {
      fr.ux = asArray(fr.ux);
      fr.uy = asArray(fr.uy);
      fr.uz = asArray(fr.uz);
      fr.us = asArray(fr.us);
      fr.ua = asArray(fr.ua);
      fr.ts = asArray(fr.ts);
      fr.tu = asArray(fr.tu);
      fr.tv = asArray(fr.tv);
      fr.uq = asArray(fr.uq).map(asArray);
      fr.uc = asArray(fr.uc).map(asArray);
    }
  }
  if (log.scenario) {
    log.scenario.uavs = asArray(log.scenario.uavs);
    log.scenario.tasks = asArray(log.scenario.tasks);
  }
  return log;
}

function numAt(arr, i) {
  if (Array.isArray(arr)) return Number(arr[i] ?? 0);
  return Number(arr ?? 0);
}

function clamp(v, lo, hi) {
  return Math.max(lo, Math.min(hi, v));
}

function round1(v) {
  return Math.round(v * 10) / 10;
}
