import * as THREE from "three";
import { OrbitControls } from "three/addons/controls/OrbitControls.js";

const TASK_COLORS = {
  waiting: 0x94a3b8,
  assigned: 0x38bdf8,
  in_progress: 0xfbbf24,
  done: 0x34d399,
  missed: 0xfb7185,
  impossible: 0xc084fc,
};

const DRONE_COLOR = 0x5eead4;
const FLASH_COLOR = 0xf97316;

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

    this.root = new THREE.Group();
    this.scene.add(this.root);
    this.droneMeshes = [];
    this.taskMeshes = [];
    this.arrowGroup = new THREE.Group();
    this.scene.add(this.arrowGroup);
    this.flashUntil = {};
    this.raycaster = new THREE.Raycaster();
    this.pointer = new THREE.Vector2();
    this.ground = null;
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
    for (const m of this.droneMeshes) this.root.remove(m);
    for (const m of this.taskMeshes) this.root.remove(m);
    this.droneMeshes = [];
    this.taskMeshes = [];
    this.clearArrows();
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
    this.clearActors();
    scenario.uavs.forEach((uav, i) => {
      const mesh = makeDroneMesh();
      const p = toThree(uav.position[0], uav.position[1], uav.position[2]);
      mesh.position.copy(p);
      mesh.userData = { kind: "drone", index: i };
      if (selected && selected.kind === "drone" && selected.index === i) {
        mesh.scale.setScalar(1.25);
      }
      this.root.add(mesh);
      this.droneMeshes.push(mesh);
    });
    scenario.tasks.forEach((task, i) => {
      const released = (task.releaseTime || 0) <= 0;
      const mesh = makeTaskMesh(released ? "waiting" : "waiting");
      const p = toThree(task.location[0], task.location[1], task.location[2]);
      mesh.position.copy(p);
      mesh.userData = { kind: "task", index: i };
      if (!released) mesh.material.opacity = 0.35;
      if (selected && selected.kind === "task" && selected.index === i) {
        mesh.scale.setScalar(1.35);
      }
      this.root.add(mesh);
      this.taskMeshes.push(mesh);
    });
  }

  /**
   * Draw one interpolated replay frame.
   * @param {object} scenario
   * @param {object} frameA
   * @param {object} frameB
   * @param {number} alpha
   * @param {number} nowMs
   */
  showFrame(scenario, frameA, frameB, alpha, nowMs) {
    const nU = scenario.uavs.length;
    const nT = scenario.tasks.length;
    if (this.droneMeshes.length !== nU || this.taskMeshes.length !== nT) {
      this.clearActors();
      for (let i = 0; i < nU; i += 1) {
        const mesh = makeDroneMesh();
        mesh.userData = { kind: "drone", index: i };
        this.root.add(mesh);
        this.droneMeshes.push(mesh);
      }
      for (let j = 0; j < nT; j += 1) {
        const mesh = makeTaskMesh("waiting");
        mesh.userData = { kind: "task", index: j };
        this.root.add(mesh);
        this.taskMeshes.push(mesh);
      }
    }

    for (let i = 0; i < nU; i += 1) {
      const x = lerp(numAt(frameA.ux, i), numAt(frameB.ux, i), alpha);
      const y = lerp(numAt(frameA.uy, i), numAt(frameB.uy, i), alpha);
      const z = lerp(numAt(frameA.uz, i), numAt(frameB.uz, i), alpha);
      this.droneMeshes[i].position.copy(toThree(x, y, z));
      const flashing = (this.flashUntil[i] || 0) > nowMs;
      this.droneMeshes[i].material.color.setHex(flashing ? FLASH_COLOR : DRONE_COLOR);
      this.droneMeshes[i].material.emissive.setHex(flashing ? 0x7c2d12 : 0x042f2e);
    }

    for (let j = 0; j < nT; j += 1) {
      const task = scenario.tasks[j];
      const visual = strAt(frameA.tv, j) || "waiting";
      const mesh = this.taskMeshes[j];
      mesh.position.copy(toThree(task.location[0], task.location[1], task.location[2]));
      mesh.material.color.setHex(TASK_COLORS[visual] || TASK_COLORS.waiting);
      const pending = visual === "waiting" && (task.releaseTime || 0) > frameA.t;
      mesh.material.opacity = pending ? 0.28 : 1;
      mesh.visible = true;
    }
  }

  flashDrone(index, nowMs) {
    this.flashUntil[index] = nowMs + 900;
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
    const arrow = new THREE.ArrowHelper(dir.normalize(), a, len, 0xf472b6, 3.2, 2.2);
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
    const actors = [...this.droneMeshes, ...this.taskMeshes];
    const hits = this.raycaster.intersectObjects(actors, false);
    if (hits.length) {
      return { kind: hits[0].object.userData.kind, index: hits[0].object.userData.index };
    }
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
  }

  copyCameraFrom(other) {
    this.camera.position.copy(other.camera.position);
    this.controls.target.copy(other.controls.target);
  }
}

function makeDroneMesh() {
  const geom = new THREE.ConeGeometry(1.6, 3.4, 10);
  const mat = new THREE.MeshStandardMaterial({
    color: DRONE_COLOR,
    emissive: 0x042f2e,
    roughness: 0.35,
    metalness: 0.2,
  });
  const mesh = new THREE.Mesh(geom, mat);
  return mesh;
}

function makeTaskMesh(visual) {
  const geom = new THREE.SphereGeometry(1.35, 16, 12);
  const mat = new THREE.MeshStandardMaterial({
    color: TASK_COLORS[visual] || TASK_COLORS.waiting,
    transparent: true,
    opacity: 1,
    roughness: 0.4,
  });
  return new THREE.Mesh(geom, mat);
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
