import { Canvas, useFrame, useThree, type ThreeEvent } from "@react-three/fiber";
import { ContactShadows, Html, Line, OrbitControls } from "@react-three/drei";
import { Bloom, EffectComposer } from "@react-three/postprocessing";
import { useEffect, useMemo, useRef, useState } from "react";
import * as THREE from "three";

import { bracket, frameAt, lerp } from "@/lib/log";
import { palette, type TaskVisualState, type UavVisualState } from "@/lib/palette";
import type { RunLog, Scenario, Selection, Tool } from "@/lib/types";
import { Ground } from "@/scene/Ground";
import { Quadcopter } from "@/scene/Quadcopter";
import {
  TaskAssignedIcon,
  TaskDoneIcon,
  TaskImpossibleIcon,
  TaskMissedIcon,
  TaskWaitingIcon,
} from "@/components/StateIcons";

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
  useEffect(() => {
    // Slightly elevated three-quarter view that frames the whole 100 x 100 map.
    const aspect = size.width / Math.max(1, size.height);
    if (aspect < 1.15) {
      // Narrow panes (Both mode): near top-down view so the map uses the pane height.
      const pull = Math.min(2.0, 1.0 / Math.max(0.4, aspect));
      camera.position.set(50, 128 * pull, 50 + 22 * pull);
      camera.lookAt(50, 0, 50);
    } else {
      camera.position.set(50, 92, 107);
      camera.lookAt(50, 0, 47);
    }
    camera.updateProjectionMatrix();
  }, [camera, size.width, size.height]);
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

  return <OrbitControls ref={controls} enableDamping dampingFactor={0.08} makeDefault target={[50, 0, 47]} maxPolarAngle={Math.PI / 2.15} minDistance={25} maxDistance={260} />;
}

function ProgressDiamond({ progress }: { progress: number }) {
  const r = 6.6;
  const c = 2 * Math.PI * r;
  return (
    <svg viewBox="0 0 16 16" className="size-full" aria-hidden="true">
      <circle cx="8" cy="8" r={r} fill="none" stroke={palette.progress} strokeOpacity={0.25} strokeWidth="1.1" />
      <circle
        cx="8"
        cy="8"
        r={r}
        fill="none"
        stroke={palette.progress}
        strokeWidth="1.3"
        strokeDasharray={c}
        strokeDashoffset={c * (1 - Math.max(0.03, Math.min(1, progress)))}
        transform="rotate(-90 8 8)"
      />
      <path d="M8 3.4 12.6 8 8 12.6 3.4 8Z" fill={palette.progress} />
    </svg>
  );
}

function TaskMarker({
  state,
  selected,
  hovered,
  progress,
  midway,
  midwayAge,
  reassigned,
  doneAge,
  missedAge,
  label,
}: {
  state: TaskVisualState;
  selected: boolean;
  hovered: boolean;
  progress: number;
  midway: boolean;
  midwayAge: number;
  reassigned: boolean;
  doneAge: number;
  missedAge: number;
  label: string;
}) {
  const settledDone = state === "done" && doneAge > 2;
  const size = settledDone ? 11 : state === "done" ? Math.max(11, 18 - doneAge * 3.5) : 18;
  const scale = hovered ? 1.3 : 1;
  return (
    <Html center zIndexRange={[6, 0]} style={{ pointerEvents: "none" }}>
      <div className="relative" style={{ width: size, height: size, transform: "scale(" + scale + ")" }}>
        {midway ? (
          <span
            className="absolute rounded-full border-2"
            style={{
              inset: -6 - midwayAge * 5,
              borderColor: palette.midway,
              opacity: Math.max(0, 1 - midwayAge / 2.5),
            }}
          />
        ) : null}
        {state === "done" && doneAge < 1.2 ? (
          <span
            className="absolute rounded-full border-2"
            style={{ inset: -4 - doneAge * 9, borderColor: palette.done, opacity: 1 - doneAge / 1.2 }}
          />
        ) : null}
        {reassigned ? (
          <span className="absolute rounded-full border-2" style={{ inset: -4, borderColor: palette.reassign }} />
        ) : null}
        {selected ? <span className="absolute rounded-sm border border-slate-100" style={{ inset: -7 }} /> : null}
        {state === "waiting" ? <TaskWaitingIcon className="size-full" /> : null}
        {state === "assigned" ? <TaskAssignedIcon className="size-full" /> : null}
        {state === "in_progress" ? <ProgressDiamond progress={progress} /> : null}
        {state === "done" ? (
          <span className="block size-full" style={{ opacity: settledDone ? 0.7 : 1 }}>
            <TaskDoneIcon className="size-full" />
          </span>
        ) : null}
        {state === "missed" ? (
          <span className="block size-full" style={{ opacity: Math.max(0.45, 1 - missedAge / 4) }}>
            <TaskMissedIcon className="size-full" />
          </span>
        ) : null}
        {state === "impossible" ? <TaskImpossibleIcon className="size-full" /> : null}
        {hovered || selected ? (
          <span className="absolute top-full left-1/2 mt-0.5 -translate-x-1/2 rounded-sm border border-border bg-card px-1 font-mono text-[10px] leading-tight text-foreground tabular-nums">
            {label}
          </span>
        ) : null}
      </div>
    </Html>
  );
}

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
}: Omit<MissionCanvasProps, "label">) {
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

  // Vertical offsets (px) so UAV labels do not overlap when drones fly close together.
  const labelShift = useMemo(() => {
    // Place labels in screen space (approx. projection for the default camera) and
    // push a label upward until it clears every label already placed.
    const W = 800;
    const H = 600;
    const cam = [50, 92, 107];
    const tgt = [50, 0, 47];
    const f = [tgt[0] - cam[0], tgt[1] - cam[1], tgt[2] - cam[2]];
    const fl = Math.hypot(f[0], f[1], f[2]);
    f[0] /= fl; f[1] /= fl; f[2] /= fl;
    // right = normalize(cross(f, up))
    let r = [-f[2], 0, f[0]];
    const rl = Math.hypot(r[0], r[1], r[2]) || 1;
    r = [r[0] / rl, r[1] / rl, r[2] / rl];
    const u = [r[1] * f[2] - r[2] * f[1], r[2] * f[0] - r[0] * f[2], r[0] * f[1] - r[1] * f[0]];
    const tanHalf = Math.tan((42 * Math.PI) / 360);
    const screen = poses.map((p) => {
      const v = [p[0] - cam[0], p[2] + 2.6 - cam[1], p[1] - cam[2]];
      const z = v[0] * f[0] + v[1] * f[1] + v[2] * f[2];
      const x = v[0] * r[0] + v[1] * r[1] + v[2] * r[2];
      const y = v[0] * u[0] + v[1] * u[1] + v[2] * u[2];
      const k = H / 2 / (Math.max(1, z) * tanHalf);
      return { x: (x * k), y: -(y * k) };
    });
    void W;
    const shift = poses.map(() => 0);
    const placed: { x: number; y: number }[] = [];
    for (let i = 0; i < poses.length; i += 1) {
      let guard = 0;
      let moved = true;
      while (moved && guard < 12) {
        moved = false;
        guard += 1;
        for (const q of placed) {
          const ly = screen[i].y - 14 + shift[i];
          if (Math.abs(screen[i].x - q.x) < 46 && Math.abs(ly - q.y) < 17) {
            shift[i] -= 17;
            moved = true;
          }
        }
      }
      placed.push({ x: screen[i].x, y: screen[i].y - 14 + shift[i] });
    }
    return shift;
  }, [poses]);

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
              <Html position={[0, 2.6, 0]} center zIndexRange={[12, 7]} style={{ pointerEvents: "none" }}>
                <div
                  className="rounded-sm border border-border bg-card/90 px-1 font-mono text-[10px] leading-4 whitespace-nowrap text-foreground tabular-nums"
                  style={{ transform: "translateY(" + (-14 + labelShift[i]) + "px)" }}
                >
                  UAV-{i + 1}
                </div>
              </Html>
              {visual.lost.length ? (
                <Html position={[0, 3.3, 0]} center zIndexRange={[12, 7]} style={{ pointerEvents: "none" }}>
                  <div
                    className="rounded-sm border px-1 font-mono text-[10px] leading-4 whitespace-nowrap"
                    style={{
                      transform: "translateY(" + (12 - labelShift[i]) + "px)",
                      borderColor: palette.loss,
                      color: "#fda4af",
                      background: "#1a0d12",
                    }}
                  >
                    −{visual.lost.join(" −")}
                  </div>
                </Html>
              ) : null}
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
                color="#3b82f6"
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
        const state = taskState(run, i, time);
        const startT = events.started[i + 1];
        const progress = startT == null ? 0 : Math.max(0, Math.min(1, (time - startT) / (task.execTime || 1)));
        const releasedAt = events.released[i + 1];
        const reassignedAt = events.reassigned[i + 1];
        const doneAt = events.completed[i + 1];
        const missedAt = events.missed[i + 1];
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
            <TaskMarker
              state={state}
              selected={selected?.kind === "task" && selected.index === i}
              hovered={hoverTask === i}
              label={"T" + (i + 1)}
              progress={progress}
              midway={releasedAt != null && (task.releaseTime || 0) > 0 && time - releasedAt < 2.5}
              midwayAge={releasedAt == null ? 0 : time - releasedAt}
              reassigned={reassignedAt != null && time - reassignedAt < 4}
              doneAge={doneAt == null ? 0 : time - doneAt}
              missedAge={missedAt == null ? 0 : time - missedAt}
            />
          </group>
        );
      })}
      {events.transfers
        .filter((tr) => time - tr.t < 3)
        .map((tr, idx) => {
          const a = poses[tr.from - 1];
          const b = poses[tr.to - 1];
          if (!a || !b) return null;
          const alpha = Math.min(1, (time - tr.t) / 3);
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
                lineWidth={1.5}
              />
              <mesh position={mid}>
                <sphereGeometry args={[0.35, 10, 10]} />
                <meshBasicMaterial color={palette.reassign} />
              </mesh>
            </group>
          );
        })}
      <EffectComposer>
        <Bloom intensity={0.22} luminanceThreshold={0.72} luminanceSmoothing={0.2} />
      </EffectComposer>
    </>
  );
}

export function MissionCanvas(props: MissionCanvasProps) {
  const [hover, setHover] = useState<HoverInfo>(null);
  return (
    <div className="relative h-full min-h-0 w-full">
      <div className="pointer-events-none absolute top-2 left-2 z-10 rounded-md border border-border bg-card px-2 py-1 font-mono text-[11px] tabular-nums">
        {props.label}
      </div>
      <Canvas camera={{ position: [50, 92, 107], fov: 42 }} gl={{ antialias: true }}>
        <SceneBody
          {...props}
          onHover={(info) => {
            setHover(info);
            props.onHover?.(info);
          }}
        />
      </Canvas>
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
