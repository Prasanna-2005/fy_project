import { Canvas, useFrame, useThree, type ThreeEvent } from "@react-three/fiber";
import { ContactShadows, Line, OrbitControls } from "@react-three/drei";
import { Bloom, EffectComposer } from "@react-three/postprocessing";
import { useEffect, useMemo, useRef, useState } from "react";
import * as THREE from "three";

import { bracket, frameAt, lerp } from "@/lib/log";
import { palette, type TaskVisualState, type UavVisualState } from "@/lib/palette";
import type { RunLog, Scenario, Selection, Tool } from "@/lib/types";
import { Ground } from "@/scene/Ground";
import { Quadcopter } from "@/scene/Quadcopter";
import {
  OverlayLayer,
  OverlayProjector,
  type OverlayData,
  type TaskOverlayItem,
} from "@/scene/Overlay";

export type CameraSync = {
  position: THREE.Vector3;
  target: THREE.Vector3;
  version: number;
};

export const cameraBus: CameraSync = {
  position: new THREE.Vector3(50, 92, 107),
  target: new THREE.Vector3(50, 0, 47),
  version: 0,
};

type HoverInfo =
  | { kind: "drone"; index: number; x: number; y: number }
  | { kind: "task"; index: number; x: number; y: number }
  | null;

type MissionCanvasProps = {
  scenario: Scenario;
  run: RunLog | null;
  time: number;
  tool: Tool;
  selected: Selection;
  locked: boolean;
  label: string;
  followEvents?: boolean;
  leadCamera?: boolean;
  onGround?: (x: number, y: number) => void;
  onSelect?: (selection: Selection) => void;
  onHover?: (info: HoverInfo) => void;
};

function taskState(run: RunLog | null, index: number, time: number): TaskVisualState {
  if (!run) return "waiting";
  const { a } = bracket(run.frames, time);
  const vis = run.frames[a]?.tv[index] || "waiting";
  if (vis === "assigned" || vis === "in_progress" || vis === "done" || vis === "missed" || vis === "impossible") {
    return vis;
  }
  return "waiting";
}

function uavState(run: RunLog | null, scenario: Scenario, index: number, time: number) {
  const original = scenario.uavs[index]?.capabilities.length ?? 0;
  if (!run) return { state: "healthy" as UavVisualState, lost: [] as string[] };
  const { a } = bracket(run.frames, time);
  const remaining = run.frames[a]?.uc[index] ?? [];
  const lost = (scenario.uavs[index]?.capabilities || []).filter((cap) => !remaining.includes(cap));
  if (remaining.length === 0 && original > 0) return { state: "failed" as UavVisualState, lost };
  if (lost.length) return { state: "degraded" as UavVisualState, lost };
  return { state: "healthy" as UavVisualState, lost };
}

function FitCamera() {
  const { camera, size } = useThree();
  const controls = useThree((state) => state.controls) as unknown as
    | { target: THREE.Vector3; update: () => void }
    | null;
  useEffect(() => {
    const cam = camera as THREE.PerspectiveCamera;
    const target = new THREE.Vector3(50, 0, 50);
    // Viewing direction depends only on the pane aspect, so linked Both-mode panes agree.
    // Narrow panes (Both mode) use a near top-down view so the map uses the pane height;
    // wide panes keep the three-quarter view.
    const aspect = size.width / Math.max(1, size.height);
    const dir = (aspect < 1.15 ? new THREE.Vector3(0, 1, 0.17) : new THREE.Vector3(0, 0.8, 0.6)).normalize();
    const corners: THREE.Vector3[] = [];
    for (const x of [-2, 102]) for (const z of [-2, 102]) for (const y of [0, 15]) corners.push(new THREE.Vector3(x, y, z));
    const margin = 0.97;
    const probe = cam.clone();
    const fits = (dist: number) => {
      probe.aspect = size.width / Math.max(1, size.height);
      probe.position.copy(target).addScaledVector(dir, dist);
      probe.lookAt(target);
      probe.updateProjectionMatrix();
      probe.updateMatrixWorld(true);
      for (const c of corners) {
        const p = c.clone().project(probe);
        if (Math.abs(p.x) > margin || Math.abs(p.y) > margin || p.z > 1) return false;
      }
      return true;
    };
    let lo = 20;
    let hi = 900;
    for (let k = 0; k < 40; k += 1) {
      const mid = (lo + hi) / 2;
      if (fits(mid)) hi = mid;
      else lo = mid;
    }
    // eslint-disable-next-line react-hooks/immutability -- three.js camera is an imperative object
    cam.aspect = size.width / Math.max(1, size.height);
    cam.position.copy(target).addScaledVector(dir, hi);
    cam.lookAt(target);
    cam.updateProjectionMatrix();
    if (controls) {
      controls.target.copy(target);
      controls.update();
    }
  }, [camera, controls, size.width, size.height]);
  return null;
}

function CameraRig({
  followEvents,
  run,
  time,
  leadCamera,
}: {
  followEvents: boolean;
  run: RunLog | null;
  time: number;
  leadCamera: boolean;
}) {
  const { camera } = useThree();
  const controls = useRef<React.ComponentRef<typeof OrbitControls>>(null);
  const lastLoss = useRef(-1);

  useFrame(() => {
    if (!leadCamera) {
      camera.position.lerp(cameraBus.position, 0.18);
      controls.current?.target.lerp(cameraBus.target, 0.18);
      controls.current?.update();
      return;
    }
    if (followEvents && run) {
      const loss = [...run.events].reverse().find((ev) => ev.type === "payload_lost" && ev.t <= time && time - ev.t < 3);
      if (loss && loss.t !== lastLoss.current) {
        lastLoss.current = loss.t;
        const { a } = bracket(run.frames, time);
        const frame = run.frames[a];
        const i = (loss.uav || 1) - 1;
        const target = new THREE.Vector3(frame.ux[i] ?? 50, (frame.uz[i] ?? 10) + 4, frame.uy[i] ?? 50);
        controls.current?.target.lerp(target, 0.2);
        camera.position.lerp(new THREE.Vector3(target.x + 18, target.y + 16, target.z + 18), 0.12);
      }
    }
    if (leadCamera && controls.current) {
      cameraBus.position.copy(camera.position);
      cameraBus.target.copy(controls.current.target);
      cameraBus.version += 1;
    }
  });

  return <OrbitControls ref={controls} enableDamping dampingFactor={0.08} makeDefault target={[50, 0, 50]} maxPolarAngle={Math.PI / 2.15} minDistance={25} maxDistance={260} />;
}

type OverlayRefs = {
  data: OverlayData;
  setData: (data: OverlayData) => void;
  uavRefs: React.RefObject<(HTMLDivElement | null)[]>;
  taskRefs: React.RefObject<(HTMLDivElement | null)[]>;
  lineRefs: React.RefObject<(SVGLineElement | null)[]>;
};

function SceneBody({
  scenario,
  run,
  time,
  tool,
  selected,
  locked,
  followEvents,
  leadCamera,
  onGround,
  onSelect,
  onHover,
  overlay,
}: Omit<MissionCanvasProps, "label"> & { overlay: OverlayRefs }) {
  const poses = useMemo(() => {
    if (!run) return scenario.uavs.map((u) => u.position);
    const { a, b, alpha } = bracket(run.frames, time);
    const fa = run.frames[a];
    const fb = run.frames[b];
    return scenario.uavs.map((_, i) => [
      lerp(fa.ux[i] ?? 0, fb.ux[i] ?? 0, alpha),
      lerp(fa.uy[i] ?? 0, fb.uy[i] ?? 0, alpha),
      lerp(fa.uz[i] ?? 0, fb.uz[i] ?? 0, alpha),
    ]);
  }, [run, scenario, time]);

  const headings = useMemo(() => {
    if (!run) return scenario.uavs.map(() => 0);
    const here = frameAt(run, time);
    const ahead = frameAt(run, time + 1.5);
    const back = frameAt(run, Math.max(0, time - 1.5));
    return scenario.uavs.map((_, i) => {
      let dx = (ahead.ux[i] ?? 0) - (here.ux[i] ?? 0);
      let dy = (ahead.uy[i] ?? 0) - (here.uy[i] ?? 0);
      if (Math.hypot(dx, dy) < 0.05) {
        dx = (here.ux[i] ?? 0) - (back.ux[i] ?? 0);
        dy = (here.uy[i] ?? 0) - (back.uy[i] ?? 0);
      }
      return Math.atan2(dx, dy);
    });
  }, [run, scenario, time]);

  // Bank into turns: compare heading now with heading a moment earlier (derived from time, scrub-safe).
  const banks = useMemo(() => {
    if (!run) return scenario.uavs.map(() => 0);
    const h = (t: number, i: number) => {
      const a = frameAt(run, t);
      const b = frameAt(run, t + 1.5);
      return Math.atan2((b.ux[i] ?? 0) - (a.ux[i] ?? 0), (b.uy[i] ?? 0) - (a.uy[i] ?? 0));
    };
    return scenario.uavs.map((_, i) => {
      let d = h(time, i) - h(Math.max(0, time - 1.5), i);
      while (d > Math.PI) d -= Math.PI * 2;
      while (d < -Math.PI) d += Math.PI * 2;
      return Math.max(-0.35, Math.min(0.35, d * 0.6));
    });
  }, [run, scenario, time]);

  // Fading motion trail over the previous ~8 s, sampled from logged frames.
  const trails = useMemo(() => {
    if (!run) return scenario.uavs.map(() => [] as { pts: [number, number, number][]; age: number }[]);
    return scenario.uavs.map((_, i) => {
      const segs: { pts: [number, number, number][]; age: number }[] = [];
      const frames = run.frames.filter((f) => f.t <= time && f.t >= time - 8);
      for (let k = 1; k < frames.length; k += 1) {
        const f0 = frames[k - 1];
        const f1 = frames[k];
        const p0: [number, number, number] = [f0.ux[i] ?? 0, (f0.uz[i] ?? 0) - 0.2, f0.uy[i] ?? 0];
        const p1: [number, number, number] = [f1.ux[i] ?? 0, (f1.uz[i] ?? 0) - 0.2, f1.uy[i] ?? 0];
        if (Math.hypot(p1[0] - p0[0], p1[2] - p0[2]) < 0.05) continue;
        segs.push({ pts: [p0, p1], age: (time - f1.t) / 8 });
      }
      return segs;
    });
  }, [run, scenario, time]);

  const events = useMemo(() => {
    const started: Record<number, number> = {};
    const released: Record<number, number> = {};
    const reassigned: Record<number, number> = {};
    const completed: Record<number, number> = {};
    const missed: Record<number, number> = {};
    const losses: { t: number; uav: number; payload: string }[] = [];
    const transfers: { t: number; from: number; to: number }[] = [];
    if (!run) return { started, released, reassigned, completed, missed, losses, transfers };
    for (const ev of run.events) {
      if (ev.t > time) break;
      if (ev.type === "started") started[ev.task] = ev.t;
      if (ev.type === "released") released[ev.task] = ev.t;
      if (ev.type === "reassigned") reassigned[ev.task] = ev.t;
      if (ev.type === "completed") completed[ev.task] = ev.t;
      if (ev.type === "deadline_missed") missed[ev.task] = ev.t;
      if (ev.type === "payload_lost") losses.push({ t: ev.t, uav: ev.uav, payload: ev.payload });
      if (ev.type === "reassigned" && ev.from > 0 && ev.to > 0) transfers.push({ t: ev.t, from: ev.from, to: ev.to });
    }
    return { started, released, reassigned, completed, missed, losses, transfers };
  }, [run, time]);

  const frame = run ? run.frames[bracket(run.frames, time).a] : null;
  const [hoverTask, setHoverTask] = useState<number | null>(null);

  const overlayData: OverlayData = {
    uavs: poses.map((pos, i) => ({
      pos: [pos[0], pos[2], pos[1]] as [number, number, number],
      lost: uavState(run, scenario, i, time).lost,
    })),
    tasks: scenario.tasks.map((task, i) => {
      const releasedAt = events.released[i + 1];
      const reassignedAt = events.reassigned[i + 1];
      const doneAt = events.completed[i + 1];
      const missedAt = events.missed[i + 1];
      const startT = events.started[i + 1];
      const item: TaskOverlayItem = {
        pos: [task.location[0], task.location[2], task.location[1]],
        state: taskState(run, i, time),
        selected: selected?.kind === "task" && selected.index === i,
        hovered: hoverTask === i,
        progress: startT == null ? 0 : Math.max(0, Math.min(1, (time - startT) / (task.execTime || 1))),
        midway: releasedAt != null && (task.releaseTime || 0) > 0 && time - releasedAt < 2.5,
        midwayAge: releasedAt == null ? 0 : time - releasedAt,
        reassigned: reassignedAt != null && time - reassignedAt < 4,
        doneAge: doneAt == null ? 0 : time - doneAt,
        missedAge: missedAt == null ? 0 : time - missedAt,
        label: "T" + (i + 1),
      };
      return item;
    }),
  };
  const overlaySig = JSON.stringify(overlayData);
  const setOverlayData = overlay.setData;
  useEffect(() => {
    setOverlayData(overlayData);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [overlaySig, setOverlayData]);

  return (
    <>
      <color attach="background" args={["#0f141b"]} />
      <fog attach="fog" args={["#0f141b", 140, 240]} />
      <ambientLight intensity={0.42} />
      <directionalLight position={[30, 60, 20]} intensity={0.95} />
      <Ground locked={locked || Boolean(run)} tool={tool} onGround={onGround} />
      <ContactShadows position={[50, 0.02, 50]} opacity={0.35} scale={100} blur={2.2} far={20} />
      <FitCamera />
      <CameraRig
        followEvents={Boolean(followEvents)}
        run={run}
        time={time}
        leadCamera={leadCamera !== false}
      />
      {poses.map((pos, i) => {
        const visual = uavState(run, scenario, i, time);
        const currentTask = frame?.ua[i] ?? 0;
        const queue = frame?.uq[i] ?? [];
        const recentLoss = events.losses.find((loss) => loss.uav === i + 1 && time - loss.t < 2.4);
        return (
          <group key={`uav-${i}`}>
            <mesh position={[pos[0], 0.04, pos[1]]} rotation={[-Math.PI / 2, 0, 0]}>
              <circleGeometry args={[1.6, 16]} />
              <meshBasicMaterial color="#000000" transparent opacity={0.28} />
            </mesh>
            <Line points={[[pos[0], 0.05, pos[1]], [pos[0], pos[2], pos[1]]]} color="#334155" lineWidth={1} />
            <group
              position={[pos[0], pos[2], pos[1]]}
              rotation={[0, headings[i], banks[i] ?? 0]}
              onClick={(event: ThreeEvent<MouseEvent>) => {
                event.stopPropagation();
                onSelect?.({ kind: "drone", index: i });
              }}
              onPointerOver={(event) => {
                event.stopPropagation();
                onHover?.({ kind: "drone", index: i, x: event.clientX, y: event.clientY });
              }}
              onPointerOut={() => onHover?.(null)}
            >
              <Quadcopter state={visual.state} spinning={Boolean(run)} />
              {recentLoss && time - recentLoss.t < 1.6
                ? Array.from({ length: 12 }, (_, k) => {
                    const age = time - recentLoss.t;
                    const ang = (k / 12) * Math.PI * 2 + k * 0.37;
                    const r = 0.8 + age * 4.2;
                    const up = Math.sin(k * 1.7) * age * 1.6;
                    return (
                      <mesh key={"spark-" + k} position={[Math.cos(ang) * r, up, Math.sin(ang) * r]}>
                        <sphereGeometry args={[0.16 * Math.max(0.2, 1 - age / 1.6), 6, 6]} />
                        <meshBasicMaterial color={k % 3 === 0 ? "#fb7185" : palette.loss} transparent opacity={Math.max(0, 1 - age / 1.6)} />
                      </mesh>
                    );
                  })
                : null}
              {recentLoss ? (
                <mesh rotation={[Math.PI / 2, 0, 0]}>
                  <torusGeometry args={[2.2 + (time - recentLoss.t) * 1.8, 0.08, 8, 24]} />
                  <meshBasicMaterial color={palette.loss} transparent opacity={Math.max(0, 1 - (time - recentLoss.t) / 2.4)} />
                </mesh>
              ) : null}
            </group>
            {trails[i].map((seg, k) => (
              <Line
                key={"trail-" + i + "-" + k}
                points={seg.pts}
                color="#93c5fd"
                lineWidth={1.6}
                transparent
                opacity={Math.max(0.05, 0.55 * (1 - seg.age))}
              />
            ))}
            {currentTask > 0 && scenario.tasks[currentTask - 1] ? (
              <Line
                points={[
                  [pos[0], pos[2], pos[1]],
                  [
                    scenario.tasks[currentTask - 1].location[0],
                    scenario.tasks[currentTask - 1].location[2],
                    scenario.tasks[currentTask - 1].location[1],
                  ],
                ]}
                color="#60a5fa"
                transparent
                opacity={0.45}
                dashed
                dashSize={1.2}
                gapSize={0.8}
                lineWidth={1}
              />
            ) : null}
            {queue.slice(1, 4).map((taskId) => {
              const task = scenario.tasks[taskId - 1];
              if (!task) return null;
              return (
                <Line
                  key={`q-${i}-${taskId}`}
                  points={[
                    [pos[0], pos[2], pos[1]],
                    [task.location[0], task.location[2], task.location[1]],
                  ]}
                  color="#334155"
                  lineWidth={1}
                  transparent
                  opacity={0.35}
                />
              );
            })}
          </group>
        );
      })}
      {scenario.tasks.map((task, i) => {
        return (
          <group
            key={`task-${i}`}
            position={[task.location[0], task.location[2], task.location[1]]}
            onClick={(event) => {
              event.stopPropagation();
              onSelect?.({ kind: "task", index: i });
            }}
            onPointerOver={(event) => {
              event.stopPropagation();
              onHover?.({ kind: "task", index: i, x: event.clientX, y: event.clientY });
              setHoverTask(i);
            }}
            onPointerOut={() => {
              onHover?.(null);
              setHoverTask(null);
            }}
          >
            <mesh>
              <sphereGeometry args={[2.2, 8, 8]} />
              <meshBasicMaterial transparent opacity={0} depthWrite={false} />
            </mesh>
          </group>
        );
      })}
            {events.transfers
        .filter((tr) => time - tr.t < 1.2)
        .map((tr, idx) => {
          const a = poses[tr.from - 1];
          const b = poses[tr.to - 1];
          if (!a || !b) return null;
          const alpha = Math.min(1, (time - tr.t) / 1.2);
          const fade = Math.max(0, 1 - (time - tr.t) / 1.2);
          const mid: [number, number, number] = [
            lerp(a[0], b[0], alpha),
            lerp(a[2], b[2], alpha) + 4,
            lerp(a[1], b[1], alpha),
          ];
          return (
            <group key={`arc-${idx}-${tr.t}`}>
              <Line
                points={[
                  [a[0], a[2], a[1]],
                  [(a[0] + b[0]) / 2, Math.max(a[2], b[2]) + 8, (a[1] + b[1]) / 2],
                  [b[0], b[2], b[1]],
                ]}
                color={palette.reassign}
                lineWidth={1}
                transparent
                opacity={0.45 * fade}
              />
              <mesh position={mid}>
                <sphereGeometry args={[0.35, 10, 10]} />
                <meshBasicMaterial color={palette.reassign} transparent opacity={Math.max(0.25, fade)} />
              </mesh>
            </group>
          );
        })}
      <OverlayProjector data={overlayData} uavRefs={overlay.uavRefs} taskRefs={overlay.taskRefs} lineRefs={overlay.lineRefs} />
      <EffectComposer>
        <Bloom intensity={0.22} luminanceThreshold={0.72} luminanceSmoothing={0.2} />
      </EffectComposer>
    </>
  );
}

export function MissionCanvas(props: MissionCanvasProps) {
  const [hover, setHover] = useState<HoverInfo>(null);
  const [overlayData, setOverlayData] = useState<OverlayData>({ uavs: [], tasks: [] });
  const uavRefs = useRef<(HTMLDivElement | null)[]>([]);
  const taskRefs = useRef<(HTMLDivElement | null)[]>([]);
  const lineRefs = useRef<(SVGLineElement | null)[]>([]);
  const overlay: OverlayRefs = { data: overlayData, setData: setOverlayData, uavRefs, taskRefs, lineRefs };
  return (
    <div className="relative h-full min-h-0 w-full">
      <div className="pointer-events-none absolute top-2 left-2 z-10 rounded-md border border-border bg-card px-2 py-1 font-mono text-[11px] tabular-nums">
        {props.label}
      </div>
      <Canvas camera={{ position: [50, 92, 107], fov: 42 }} gl={{ antialias: true }}>
        <SceneBody
          overlay={overlay}
          {...props}
          onHover={(info) => {
            setHover(info);
            props.onHover?.(info);
          }}
        />
      </Canvas>
      <OverlayLayer data={overlayData} uavRefs={uavRefs} taskRefs={taskRefs} lineRefs={lineRefs} />
      {hover ? <HoverCardOverlay hover={hover} scenario={props.scenario} run={props.run} time={props.time} /> : null}
    </div>
  );
}

function HoverCardOverlay({
  hover,
  scenario,
  run,
  time,
}: {
  hover: NonNullable<HoverInfo>;
  scenario: Scenario;
  run: RunLog | null;
  time: number;
}) {
  const frame = run ? run.frames[bracket(run.frames, time).a] : null;
  if (hover.kind === "drone") {
    const uav = scenario.uavs[hover.index];
    const remaining = frame?.uc[hover.index] ?? uav.capabilities;
    const queue = frame?.uq[hover.index] ?? [];
    return (
      <div
        className="pointer-events-none absolute z-20 w-52 rounded-md border border-border bg-card p-2 text-xs"
        style={{ left: 12, bottom: 12 }}
      >
        <div className="font-medium">UAV-{hover.index + 1}</div>
        <div className="mt-1 text-muted-foreground">
          Payloads:{" "}
          {uav.capabilities.map((cap) => (
            <span key={cap} className={remaining.includes(cap) ? "" : "line-through"}>
              {cap}{" "}
            </span>
          ))}
        </div>
        <div>Queue: {queue.length ? queue.map((q) => `T${q}`).join(" → ") : "(empty)"}</div>
        <div>State: {frame?.us[hover.index] ?? "setup"}</div>
      </div>
    );
  }
  const task = scenario.tasks[hover.index];
  const vis = frame?.tv[hover.index] ?? "waiting";
  const assigned = frame?.tu[hover.index] ?? 0;
  return (
    <div
      className="pointer-events-none absolute z-20 w-56 rounded-md border border-border bg-card p-2 text-xs"
      style={{ left: 12, bottom: 12 }}
    >
      <div className="font-medium">T{hover.index + 1}</div>
      <div>Payload: {task.requiredCap}</div>
      <div className="font-mono tabular-nums">
        Release {task.releaseTime}s · Deadline {task.deadline}s
      </div>
      <div>
        State: {vis}
        {assigned ? ` · UAV-${assigned}` : ""}
      </div>
      {vis === "impossible" ? (
        <div className="mt-1 text-muted-foreground">
          Static feasibility bound: may still miss its deadline under contention
        </div>
      ) : null}
    </div>
  );
}
