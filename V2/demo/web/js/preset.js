/** Seeded demo-preset generator. Same seed always rebuilds the same scenario. */

export const WORLD = { size: [100, 100, 25] };
export const CAPABILITIES = ["Camera", "Thermal"];
export const T_END = 250;
export const DT = 1;

function mulberry32(seed) {
  let a = seed >>> 0;
  return function rand() {
    a |= 0;
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

/**
 * Build a 5-drone / 18-task preset with two payload failures.
 * @param {number} seed
 */
export function buildPreset(seed) {
  const rand = mulberry32(Number(seed) || 1);
  const nT = 25;
  const uavs = [
    { name: "UAV1", position: [12, 12, 10], capabilities: ["Camera", "Thermal"], speed: 5 },
    { name: "UAV2", position: [12, 18, 10], capabilities: ["Camera"], speed: 5 },
    { name: "UAV3", position: [18, 12, 10], capabilities: ["Thermal"], speed: 5 },
    { name: "UAV4", position: [18, 18, 10], capabilities: ["Camera", "Thermal"], speed: 5 },
    { name: "UAV5", position: [15, 15, 12], capabilities: ["Camera", "Thermal"], speed: 5 },
  ];

  const tasks = [];
  const nAtZero = Math.round(0.4 * nT);
  const order = [...Array(nT).keys()];
  for (let i = order.length - 1; i > 0; i -= 1) {
    const j = Math.floor(rand() * (i + 1));
    [order[i], order[j]] = [order[j], order[i]];
  }
  const late = new Set(order.slice(nAtZero));

  for (let j = 0; j < nT; j += 1) {
    const x = 10 + 80 * rand();
    const y = 10 + 80 * rand();
    const z = 4 + 16 * rand();
    const requiredCap = j % 2 === 0 ? "Camera" : "Thermal";
    const execTime = 16 + Math.round(8 * rand());
    const priority = (j % 3) + 1;
    const releaseTime = late.has(j) ? Math.round(140 * rand()) : 0;
    const dist = Math.hypot(x - 15, y - 15, z - 10);
    const relDeadline = Math.round(Math.max(70, dist / 5 + 55 + 25 * rand()));
    tasks.push({
      name: `Task${j + 1}`,
      location: [round1(x), round1(y), round1(z)],
      requiredCap,
      execTime,
      priority,
      releaseTime,
      deadline: Math.min(T_END, releaseTime + relDeadline),
    });
  }

  // Specialist drones: losing their only payload forces remaining queued
  // tasks of that type to be recovered, independent of the seed.
  const payloadFailures = [
    { uavIndex: 2, capability: "Camera", changeTime: 48 },
    { uavIndex: 3, capability: "Thermal", changeTime: 88 },
  ];

  return {
    world: WORLD,
    tEnd: T_END,
    dt: DT,
    initMode: "priority",
    seed: Number(seed) || 1,
    capabilities: CAPABILITIES.slice(),
    uavs,
    tasks,
    payloadFailures,
    capabilityChanges: payloadFailures,
  };
}

export function emptyScenario() {
  return {
    world: WORLD,
    tEnd: T_END,
    dt: DT,
    initMode: "priority",
    seed: 7,
    capabilities: CAPABILITIES.slice(),
    uavs: [],
    tasks: [],
    payloadFailures: [],
    capabilityChanges: [],
  };
}

function round1(v) {
  return Math.round(v * 10) / 10;
}
