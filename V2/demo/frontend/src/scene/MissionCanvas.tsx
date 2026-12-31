import { Canvas, useFrame, useThree, type ThreeEvent } from "@react-three/fiber";
import { ContactShadows, Html, Line, OrbitControls } from "@react-three/drei";
import { Bloom, EffectComposer } from "@react-three/postprocessing";
import { useEffect, useMemo, useRef, useState } from "react";
import * as THREE from "three";

import { bracket, lerp } from "@/lib/log";
import { palette, type TaskVisualState, type UavVisualState } from "@/lib/palette";
import type { RunLog, Scenario, Selection, Tool } from "@/lib/types";
import { Ground } from "@/scene/Ground";
import { Quadcopter } from "@/scene/Quadcopter";

export type CameraSync = {
  position: THREE.Vector3;
  target: THREE.Vector3;
  version: number;
};

export const cameraBus: CameraSync = {
  position: new THREE.Vector3(50, 78, 128),
  target: new THREE.Vector3(50, 0, 50),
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
    camera.position.set(50, 92, 138);
    camera.lookAt(50, 0, 50);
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

  return <OrbitControls ref={controls} enableDamping makeDefault target={[50, 0, 50]} />;
}

function TaskMarker({
  state,
  selected,
  progress,
  midway,
  reassigned,
  doneAge,
  missedAge,
}: {
  state: TaskVisualState;
  selected: boolean;
  progress: number;
  midway: boolean;
  reassigned: boolean;
  doneAge: number;
  missedAge: number;
}) {
  if (state === "done" && doneAge > 2) {
    return (
      <Html center distanceFactor={18} style={{ pointerEvents: "none" }}>
        <div className="font-mono text-[11px] text-emerald-400">✓</div>
      </Html>
    );
  }
  return (
    <group scale={state === "done" ? 0.7 : 1}>
      {state === "waiting" ? (
        <mesh>
          <octahedronGeometry args={[1.05]} />
          <meshStandardMaterial color={palette.waiting} wireframe transparent opacity={0.7} />
        </mesh>
      ) : null}
      {state === "assigned" ? (
        <mesh>
          <octahedronGeometry args={[1.1]} />
          <meshStandardMaterial color={palette.assigned} wireframe />
        </mesh>
      ) : null}
      {state === "in_progress" ? (
        <group>
          <mesh>
            <octahedronGeometry args={[1.15]} />
            <meshStandardMaterial color={palette.progress} />
          </mesh>
          <mesh rotation={[Math.PI / 2, 0, 0]}>
            <torusGeometry args={[1.7, 0.08, 8, 24, Math.PI * 2 * Math.max(0.08, progress)]} />
            <meshBasicMaterial color={palette.progress} />
          </mesh>
        </group>
      ) : null}
      {state === "done" ? (
        <group>
          <mesh>
            <octahedronGeometry args={[0.9]} />
            <meshStandardMaterial color={palette.done} />
          </mesh>
          {doneAge < 1.2 ? (
            <mesh rotation={[Math.PI / 2, 0, 0]}>
              <torusGeometry args={[1.6 + doneAge, 0.07, 8, 24]} />
              <meshBasicMaterial color={palette.done} transparent opacity={1 - doneAge / 1.2} />
            </mesh>
          ) : null}
        </group>
      ) : null}
      {state === "missed" ? (
        <Html center distanceFactor={18} style={{ pointerEvents: "none" }}>
          <div className="text-sm font-semibold text-rose-500" style={{ opacity: Math.max(0.25, 1 - missedAge / 4) }}>
            ×
          </div>
        </Html>
      ) : null}
      {state === "impossible" ? (
        <mesh>
          <boxGeometry args={[1.6, 1.6, 1.6]} />
          <meshStandardMaterial color={palette.impossible} />
        </mesh>
      ) : null}
      {midway ? (
        <mesh rotation={[Math.PI / 2, 0, 0]}>
          <torusGeometry args={[2.1, 0.08, 8, 24]} />
          <meshBasicMaterial color={palette.midway} />
        </mesh>
      ) : null}
      {reassigned ? (
        <mesh rotation={[Math.PI / 2, 0, 0]}>
          <torusGeometry args={[2.0, 0.08, 8, 24]} />
          <meshBasicMaterial color={palette.reassign} />
        </mesh>
      ) : null}
      {selected ? (
        <mesh rotation={[Math.PI / 2, 0, 0]}>
          <torusGeometry args={[2.3, 0.06, 8, 24]} />
          <meshBasicMaterial color="#e6ebf0" />
        </mesh>
      ) : null}
    </group>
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
    const { a, b } = bracket(run.frames, time);
    const fa = run.frames[a];
    const fb = run.frames[b];
    return scenario.uavs.map((_, i) => Math.atan2((fb.ux[i] ?? 0) - (fa.ux[i] ?? 0), (fb.uy[i] ?? 0) - (fa.uy[i] ?? 0)));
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
              rotation={[0, headings[i], headings[i] === 0 ? 0 : 0.12]}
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
              <Html position={[0, 2.2, 0]} center distanceFactor={18} style={{ pointerEvents: "none" }}>
                <div className="rounded-sm border border-border bg-card px-1 font-mono text-[10px] tabular-nums">
                  UAV-{i + 1}
                </div>
              </Html>
              {visual.lost.length ? (
                <Html position={[0, 3.3, 0]} center distanceFactor={16} style={{ pointerEvents: "none" }}>
                  <div className="rounded-sm border border-rose-500 bg-card px-1 font-mono text-[10px] text-rose-400">
                    −{visual.lost.join(" −")}
                  </div>
                </Html>
              ) : null}
              {recentLoss ? (
                <mesh rotation={[Math.PI / 2, 0, 0]}>
                  <torusGeometry args={[2.2 + (time - recentLoss.t) * 1.8, 0.08, 8, 24]} />
                  <meshBasicMaterial color={palette.loss} transparent opacity={Math.max(0, 1 - (time - recentLoss.t) / 2.4)} />
                </mesh>
              ) : null}
            </group>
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
            }}
            onPointerOut={() => onHover?.(null)}
          >
            <TaskMarker
              state={state}
              selected={selected?.kind === "task" && selected.index === i}
              progress={progress}
              midway={releasedAt != null && (task.releaseTime || 0) > 0 && time - releasedAt < 2.5}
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
      <Canvas camera={{ position: [50, 78, 128], fov: 42 }} gl={{ antialias: true }}>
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
