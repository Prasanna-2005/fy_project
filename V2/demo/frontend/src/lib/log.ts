import type { Frame, LiveCounts, MissionEvent, MissionLog, RunKey, RunLog, Scenario } from "@/lib/types";

export function asArray<T>(value: T | T[] | null | undefined): T[] {
  if (value == null) return [];
  return Array.isArray(value) ? value : [value];
}

export function clamp(v: number, lo: number, hi: number) {
  return Math.max(lo, Math.min(hi, v));
}

export function round1(v: number) {
  return Math.round(v * 10) / 10;
}

export function normalizeLog(log: MissionLog): MissionLog {
  for (const key of ["bdtr", "star"] as RunKey[]) {
    const run = log.runs[key];
    if (!run) continue;
    run.frames = asArray(run.frames);
    run.events = asArray(run.events);
    run.impossible = asArray(run.impossible);
    for (const fr of run.frames) {
      fr.ux = asArray(fr.ux).map(Number);
      fr.uy = asArray(fr.uy).map(Number);
      fr.uz = asArray(fr.uz).map(Number);
      fr.us = asArray(fr.us).map(String);
      fr.ua = asArray(fr.ua).map(Number);
      fr.ts = asArray(fr.ts).map(String);
      fr.tu = asArray(fr.tu).map(Number);
      fr.tv = asArray(fr.tv).map(String);
      fr.uq = asArray(fr.uq).map((q) => asArray(q).map(Number));
      fr.uc = asArray(fr.uc).map((c) => asArray(c).map(String));
    }
  }
  if (log.scenario) {
    log.scenario.uavs = asArray(log.scenario.uavs);
    log.scenario.tasks = asArray(log.scenario.tasks);
    log.scenario.payloadFailures = asArray(
      log.scenario.capabilityChanges || log.scenario.payloadFailures,
    );
    log.scenario.capabilityChanges = log.scenario.payloadFailures;
  }
  return log;
}

export function bracket(frames: Frame[], t: number) {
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

export function frameAt(run: RunLog, t: number) {
  const { a } = bracket(run.frames, t);
  return run.frames[a];
}

export function splitReallocCounts(run: RunLog, t: number) {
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

function releasedOpenCounts(run: RunLog, t: number) {
  const frame = frameAt(run, t);
  let open = 0;
  let unassigned = 0;
  for (let j = 0; j < frame.ts.length; j += 1) {
    const st = frame.ts[j];
    const vis = frame.tv[j];
    if (st === "complete" || vis === "done") continue;
    if (st === "failed" || vis === "missed" || vis === "impossible") continue;
    // Not released yet: neither open nor unassigned.
    if (st === "pending") continue;
    open += 1;
    if (st === "unassigned" || !(frame.tu[j] > 0)) unassigned += 1;
  }
  return { open, unassigned };
}

export function liveCounts(run: RunLog, t: number, finished: boolean): LiveCounts {
  const split = splitReallocCounts(run, finished ? Number.POSITIVE_INFINITY : t);
  const current = releasedOpenCounts(run, finished ? Number.POSITIVE_INFINITY : t);
  if (finished) {
    return {
      completed: run.metrics.nCompleted ?? 0,
      missed: run.metrics.nDeadlineMiss ?? 0,
      impossible: run.metrics.nImpossible ?? 0,
      unfinished: run.metrics.nUnfinished ?? 0,
      reassignments: split.reassignments,
      midMission: split.midMission,
      recoveryAssign: split.recoveryAssign,
      unassigned: current.unassigned,
    };
  }
  const frame = frameAt(run, t);
  let completed = 0;
  let missed = 0;
  let impossible = 0;
  for (let j = 0; j < frame.ts.length; j += 1) {
    const st = frame.ts[j];
    const vis = frame.tv[j];
    if (st === "complete") completed += 1;
    else if (st === "failed" && vis === "missed") missed += 1;
    else if (vis === "impossible") impossible += 1;
  }
  return {
    completed,
    missed,
    impossible,
    unfinished: current.open,
    reassignments: split.reassignments,
    midMission: split.midMission,
    recoveryAssign: split.recoveryAssign,
    unassigned: current.unassigned,
  };
}

export function scenarioFromLog(log: MissionLog | null, fallback: Scenario): Scenario {
  if (!log) return fallback;
  return {
    ...fallback,
    ...log.scenario,
    payloadFailures: log.scenario.capabilityChanges || log.scenario.payloadFailures || [],
    capabilityChanges: log.scenario.capabilityChanges || log.scenario.payloadFailures || [],
  };
}

export function eventCategory(ev: MissionEvent) {
  if (ev.type === "released" && (ev.reason === "BDTR-MidwayRelease" || ev.t > 0)) return "midway";
  if (ev.type === "started") return "assigned";
  return ev.type;
}

export function eventUav(ev: MissionEvent) {
  if (ev.uav > 0) return ev.uav;
  if (ev.to > 0) return ev.to;
  if (ev.from > 0) return ev.from;
  return 0;
}

export function eventMessage(ev: MissionEvent) {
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

export function lerp(a: number, b: number, alpha: number) {
  return a + (b - a) * alpha;
}
