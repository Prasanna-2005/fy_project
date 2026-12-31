import * as THREE from "three";
import { OrbitControls } from "three/addons/controls/OrbitControls.js";
import { quadcopterSvg, taskIconSvg } from "./icons.js";

/** Map MATLAB (x, y, z-up) into Three.js (x, y-up, z). */
export function toThree(x, y, z) {
  return new THREE.Vector3(x, z, y);
}

export class DemoScene {
  /**
   * @param {HTMLCanvasElement} canvas
   * @param {{ worldSize?: number[] }} [opts]
   */
  constructor(canvas, opts = {}) {
    this.canvas = canvas;
    this.world = opts.worldSize || [100, 100, 25];
    this.renderer = new THREE.WebGLRenderer({ canvas, antialias: true, alpha: false });
    this.renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
    this.renderer.setClearColor(0x101820, 1);

    this.scene = new THREE.Scene();
    this.scene.fog = new THREE.Fog(0x101820, 220, 420);

    this.camera = new THREE.PerspectiveCamera(46, 1, 0.1, 1200);
    this.defaultViewDir = new THREE.Vector3(0, 118, 108).normalize();
    this.userMovedCamera = false;
    this.camera.position.set(50, 118, 158);

    this.controls = new OrbitControls(this.camera, canvas);
    this.controls.enableDamping = true;
    this.controls.target.set(50, 0, 50);
    this.controls.maxPolarAngle = Math.PI * 0.49;
    this.controls.minDistance = 40;
    this.controls.maxDistance = 520;
    this.controls.addEventListener("start", () => {
      this.userMovedCamera = true;
    });

    this.scene.add(new THREE.AmbientLight(0xc5d4e8, 0.95));
    const key = new THREE.DirectionalLight(0xffffff, 1.15);
    key.position.set(40, 80, 20);
    this.scene.add(key);
    const fill = new THREE.DirectionalLight(0x88aacc, 0.45);
    fill.position.set(-30, 40, -20);
    this.scene.add(fill);

    this.arrowGroup = new THREE.Group();
    this.scene.add(this.arrowGroup);
    this.flashUntil = {};
    this.raycaster = new THREE.Raycaster();
    this.pointer = new THREE.Vector2();
    this.ground = null;
    this.droneMarkers = [];
    this.taskMarkers = [];
    this.hover = null;
    this.selected = null;
    this.overlay = document.createElement("div");
    this.overlay.className = "marker-layer";
    this.canvas.parentElement.appendChild(this.overlay);
    this._proj = new THREE.Vector3();
    this._buildWorld();
    this.resize();
  }

  _buildWorld() {
    const [wx, wy] = this.world;
    const grid = new THREE.GridHelper(Math.max(wx, wy), 20, 0x4d7ea3, 0x2a4660);
    grid.position.set(wx / 2, 0, wy / 2);
    this.scene.add(grid);

    const plane = new THREE.Mesh(
      new THREE.PlaneGeometry(wx, wy),
      new THREE.MeshStandardMaterial({ color: 0x1a2836, roughness: 0.9, metalness: 0.05 }),
    );
    plane.rotation.x = -Math.PI / 2;
    plane.position.set(wx / 2, 0, wy / 2);
    plane.name = "ground";
    this.ground = plane;
    this.scene.add(plane);

    const edges = new THREE.LineSegments(
      new THREE.EdgesGeometry(new THREE.BoxGeometry(wx, this.world[2], wy)),
      new THREE.LineBasicMaterial({ color: 0x4d7ea3 }),
    );
    edges.position.set(wx / 2, this.world[2] / 2, wy / 2);
    this.scene.add(edges);
  }

  resize() {
    const w = this.canvas.clientWidth || this.canvas.parentElement.clientWidth;
    const h = this.canvas.clientHeight || this.canvas.parentElement.clientHeight;
    if (w < 2 || h < 2) return;
    this.camera.aspect = w / h;
    this.camera.updateProjectionMatrix();
    this.renderer.setSize(w, h, false);
    this.fitCameraToMap();
  }

  /** Keep the 100×100 m map fully in view until the user orbits or zooms. */
  fitCameraToMap() {
    if (this.userMovedCamera) return;
    const [wx, wy, wz] = this.world;
    const target = new THREE.Vector3(wx / 2, 0, wy / 2);
    const corners = [];
    for (const x of [0, wx]) {
      for (const y of [0, wz]) {
        for (const z of [0, wy]) corners.push(new THREE.Vector3(x, y, z));
      }
    }
    const margin = 0.9;
    let lo = 40;
    let hi = 700;
    for (let i = 0; i < 22; i += 1) {
      const mid = (lo + hi) / 2;
      this.camera.position.copy(target).addScaledVector(this.defaultViewDir, mid);
      this.camera.lookAt(target);
      this.camera.updateMatrixWorld(true);
      const fits = corners.every((p) => {
        const v = p.clone().project(this.camera);
        return Math.abs(v.x) <= margin && Math.abs(v.y) <= margin && v.z < 1;
      });
      if (fits) hi = mid;
      else lo = mid;
    }
    this.camera.position.copy(target).addScaledVector(this.defaultViewDir, hi);
    this.controls.target.copy(target);
    this.controls.maxDistance = Math.max(520, hi * 1.35);
    this.controls.update();
  }

  clearActors() {
    this.overlay.replaceChildren();
    this.droneMarkers = [];
    this.taskMarkers = [];
    this.clearArrows();
  }

  setHover(hit) {
    this.hover = hit;
    this._syncMarkerChrome();
  }

  setSelected(selected) {
    this.selected = selected;
    this._syncMarkerChrome();
  }

  clearArrows() {
    while (this.arrowGroup.children.length) {
      const child = this.arrowGroup.children.pop();
      this.arrowGroup.remove(child);
    }
  }

  /**
   * Draw setup-mode drones and tasks.
   * @param {object} scenario
   * @param {{ kind: string, index: number } | null} selected
   */
  showSetup(scenario, selected) {
    this.selected = selected;
    this._ensureMarkers(scenario.uavs.length, scenario.tasks.length);
    scenario.uavs.forEach((uav, i) => {
      const marker = this.droneMarkers[i];
      marker.world.copy(toThree(uav.position[0], uav.position[1], uav.position[2]));
      this._paintDrone(marker, {
        label: droneLabel(uav, i),
        state: "idle",
        lost: [],
        pulsing: false,
      });
    });
    scenario.tasks.forEach((task, i) => {
      const marker = this.taskMarkers[i];
      marker.world.copy(toThree(task.location[0], task.location[1], task.location[2]));
      const pending = (task.releaseTime || 0) > 0;
      this._paintTask(marker, {
        id: i + 1,
        state: pending ? "pending" : "waiting",
        midway: false,
        reassigned: false,
        progress: 0,
      });
    });
    this._syncMarkerChrome();
    this.updateOverlay();
  }

  /**
   * Draw one interpolated replay frame.
   * @param {object} scenario
   * @param {object} frameA
   * @param {object} frameB
   * @param {number} alpha
   * @param {number} nowMs
   */
  showFrame(scenario, frameA, frameB, alpha, nowMs, extras = {}) {
    const nU = scenario.uavs.length;
    const nT = scenario.tasks.length;
    this._ensureMarkers(nU, nT);
    const visuals = extras.taskVisuals || [];
    const droneVisuals = extras.droneVisuals || [];

    for (let i = 0; i < nU; i += 1) {
      const x = lerp(numAt(frameA.ux, i), numAt(frameB.ux, i), alpha);
      const y = lerp(numAt(frameA.uy, i), numAt(frameB.uy, i), alpha);
      const z = lerp(numAt(frameA.uz, i), numAt(frameB.uz, i), alpha);
      const marker = this.droneMarkers[i];
      marker.world.copy(toThree(x, y, z));
      const remaining = asList(frameA.uc && frameA.uc[i]);
      const original = scenario.uavs[i].capabilities || [];
      const loss = droneVisuals[i] || {};
      this._paintDrone(marker, {
        label: droneLabel(scenario.uavs[i], i),
        state: droneVisualState(strAt(frameA.us, i), remaining, original),
        lost: loss.lost || [],
        pulsing: Boolean(loss.pulsing),
      });
    }

    for (let j = 0; j < nT; j += 1) {
      const task = scenario.tasks[j];
      const visual = strAt(frameA.tv, j) || "waiting";
      const pending = visual === "waiting" && (task.releaseTime || 0) > frameA.t;
      const extra = visuals[j] || {};
      const marker = this.taskMarkers[j];
      marker.world.copy(toThree(task.location[0], task.location[1], task.location[2]));
      this._paintTask(marker, {
        id: j + 1,
        state: pending ? "pending" : visual,
        midway: Boolean(extra.midway),
        reassigned: Boolean(extra.reassigned),
        progress: Number(extra.progress || 0),
      });
    }
    this._syncMarkerChrome();
    this.updateOverlay();
  }

  /**
   * Draw a reassignment arrow between two drones.
   * @param {number[]} fromPos
   * @param {number[]} toPos
   */
  addArrow(fromPos, toPos) {
    const a = toThree(fromPos[0], fromPos[1], fromPos[2]);
    const b = toThree(toPos[0], toPos[1], toPos[2]);
    const dir = new THREE.Vector3().subVectors(b, a);
    const len = dir.length();
    if (len < 0.5) return;
    const arrow = new THREE.ArrowHelper(dir.normalize(), a, len, 0xd4a017, 3.2, 2.2);
    this.arrowGroup.add(arrow);
  }

  /**
   * @param {PointerEvent} ev
   * @returns {{ kind: string, index?: number, point?: THREE.Vector3 } | null}
   */
  pick(ev) {
    const rect = this.canvas.getBoundingClientRect();
    this.pointer.x = ((ev.clientX - rect.left) / rect.width) * 2 - 1;
    this.pointer.y = -((ev.clientY - rect.top) / rect.height) * 2 + 1;
    this.raycaster.setFromCamera(this.pointer, this.camera);
    const markerHit = this._pickMarker(ev.clientX - rect.left, ev.clientY - rect.top);
    if (markerHit) return markerHit;
    const groundHits = this.raycaster.intersectObject(this.ground, false);
    if (groundHits.length) {
      return { kind: "ground", point: groundHits[0].point };
    }
    return null;
  }

  hoverDrone(ev) {
    const hit = this.pick(ev);
    if (hit && hit.kind === "drone") return hit.index;
    return null;
  }

  hoverActor(ev) {
    const hit = this.pick(ev);
    if (hit && (hit.kind === "drone" || hit.kind === "task")) return hit;
    return null;
  }

  render() {
    this.controls.update();
    this.renderer.render(this.scene, this.camera);
    this.updateOverlay();
  }

  updateOverlay() {
    const w = this.canvas.clientWidth;
    const h = this.canvas.clientHeight;
    if (w < 2 || h < 2) return;
    const placed = [];
    for (const marker of this.taskMarkers) {
      this._placeMarker(marker, w, h, placed);
    }
    for (const marker of this.droneMarkers) {
      this._placeMarker(marker, w, h, placed);
    }
    this._offsetLabels(placed);
    this._revealTaskIds(placed);
  }

  _ensureMarkers(nU, nT) {
    if (this.droneMarkers.length === nU && this.taskMarkers.length === nT) return;
    this.clearActors();
    for (let i = 0; i < nT; i += 1) this.taskMarkers.push(this._makeTaskMarker(i));
    for (let i = 0; i < nU; i += 1) this.droneMarkers.push(this._makeDroneMarker(i));
  }

  _makeDroneMarker(index) {
    const el = document.createElement("div");
    el.className = "marker drone";
    el.dataset.kind = "drone";
    el.dataset.index = String(index);
    el.innerHTML = `<i class="loss-pulse"></i><div class="marker-icon">${quadcopterSvg()}</div><span class="marker-label"></span><span class="loss-badge"></span>`;
    this.overlay.appendChild(el);
    return { el, world: new THREE.Vector3(), kind: "drone", index, sx: 0, sy: 0, visible: false };
  }

  _makeTaskMarker(index) {
    const el = document.createElement("div");
    el.className = "marker task";
    el.dataset.kind = "task";
    el.dataset.index = String(index);
    el.innerHTML = `<div class="marker-icon"></div><span class="marker-id"></span><i class="marker-ring"></i>`;
    this.overlay.appendChild(el);
    return { el, world: new THREE.Vector3(), kind: "task", index, sx: 0, sy: 0, visible: false };
  }

  _paintDrone(marker, info) {
    const el = marker.el;
    el.className = `marker drone ${info.state}${info.pulsing ? " pulsing" : ""}${info.lost && info.lost.length ? " lost" : ""}`;
    el.querySelector(".marker-label").textContent = info.label;
    const badge = el.querySelector(".loss-badge");
    const lost = info.lost || [];
    badge.textContent = lost.map((p) => `−${p}`).join(" ");
    badge.style.display = lost.length ? "block" : "none";
  }

  _paintTask(marker, info) {
    const el = marker.el;
    const state = info.state || "waiting";
    el.className = `marker task ${state}${info.midway ? " midway" : ""}${info.reassigned ? " reassigned" : ""}`;
    const icon = el.querySelector(".marker-icon");
    if (icon.dataset.state !== state) {
      icon.innerHTML = taskIconSvg(state);
      icon.dataset.state = state;
    }
    el.querySelector(".marker-id").textContent = `T${info.id}`;
    el.style.setProperty("--progress", String(Math.max(0, Math.min(1, info.progress || 0))));
  }

  _placeMarker(marker, w, h, placed) {
    this._proj.copy(marker.world).project(this.camera);
    const visible = this._proj.z < 1 && this._proj.z > -1;
    marker.visible = visible;
    marker.sx = (this._proj.x * 0.5 + 0.5) * w;
    marker.sy = (-this._proj.y * 0.5 + 0.5) * h;
    marker.el.style.display = visible ? "flex" : "none";
    if (!visible) return;
    marker.el.style.left = `${marker.sx}px`;
    marker.el.style.top = `${marker.sy}px`;
    placed.push(marker);
  }

  _offsetLabels(placed) {
    const drones = placed
      .filter((m) => m.kind === "drone")
      .slice()
      .sort((a, b) => a.sy - b.sy || a.sx - b.sx);
    const boxes = [];
    for (const marker of drones) {
      const label = marker.el.querySelector(".marker-label");
      let shift = 0;
      for (let n = 0; n < 8; n += 1) {
        const box = {
          l: marker.sx - 22,
          r: marker.sx + 22,
          t: marker.sy + 18 + shift,
          b: marker.sy + 34 + shift,
        };
        const hit = boxes.some(
          (other) => box.l < other.r && box.r > other.l && box.t < other.b && box.b > other.t,
        );
        if (!hit) {
          boxes.push(box);
          break;
        }
        shift += 14;
      }
      label.style.transform = `translate(-50%, ${shift}px)`;
    }
  }

  _revealTaskIds(placed) {
    const tasks = placed.filter((m) => m.kind === "task");
    for (const marker of tasks) {
      let nearest = Infinity;
      for (const other of tasks) {
        if (other === marker) continue;
        const dx = marker.sx - other.sx;
        const dy = marker.sy - other.sy;
        nearest = Math.min(nearest, Math.hypot(dx, dy));
      }
      const hovered = this.hover && this.hover.kind === "task" && this.hover.index === marker.index;
      marker.el.classList.toggle("show-id", hovered || nearest > 36);
    }
  }

  _syncMarkerChrome() {
    const apply = (marker) => {
      const hovered = this.hover && this.hover.kind === marker.kind && this.hover.index === marker.index;
      const selected =
        this.selected && this.selected.kind === marker.kind && this.selected.index === marker.index;
      marker.el.classList.toggle("hover", Boolean(hovered));
      marker.el.classList.toggle("selected", Boolean(selected));
    };
    this.droneMarkers.forEach(apply);
    this.taskMarkers.forEach(apply);
  }

  _pickMarker(x, y) {
    let best = null;
    let bestDist = 18;
    for (const marker of [...this.droneMarkers, ...this.taskMarkers]) {
      if (!marker.visible) continue;
      const dist = Math.hypot(marker.sx - x, marker.sy - y);
      const limit = marker.kind === "drone" ? 18 : 16;
      if (dist <= limit && (best == null || marker.kind === "drone" || dist < bestDist)) {
        if (best && best.kind === "drone" && marker.kind !== "drone") continue;
        best = { kind: marker.kind, index: marker.index };
        bestDist = dist;
      }
    }
    return best;
  }

  copyCameraFrom(other) {
    this.camera.position.copy(other.camera.position);
    this.controls.target.copy(other.controls.target);
  }
}

function droneLabel(uav, index) {
  const name = (uav && uav.name) || "";
  if (/^UAV-?\d+$/i.test(name)) return `UAV-${index + 1}`;
  return name || `UAV-${index + 1}`;
}

function droneVisualState(us, remaining, original) {
  if (!remaining.length) return "failed";
  if (original.length && remaining.length < original.length) return "degraded";
  if (us === "idle" || !us) return "idle";
  return "active";
}

function asList(v) {
  if (v == null) return [];
  return Array.isArray(v) ? v : [v];
}

function lerp(a, b, t) {
  return a + (b - a) * t;
}

function numAt(arr, i) {
  if (arr == null) return 0;
  if (Array.isArray(arr)) return Number(arr[i] ?? 0);
  return Number(arr);
}

function strAt(arr, i) {
  if (arr == null) return "";
  if (Array.isArray(arr)) return arr[i];
  return arr;
}
