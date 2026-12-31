import { Canvas, type ThreeEvent, useFrame } from "@react-three/fiber";
import { Html, OrbitControls } from "@react-three/drei";
import { useMemo, useRef } from "react";
import type { Mesh } from "three";

import { bracket, lerp } from "@/lib/log";
import { palette, type TaskVisualState, type UavVisualState } from "@/lib/palette";
import type { RunLog, Scenario, Selection, Tool } from "@/lib/types";

type MissionCanvasProps = {
  scenario: Scenario;
  run: RunLog | null;
  time: number;
  tool: Tool;
  selected: Selection;
  locked: boolean;
  label: string;
  onGround?: (x: number, y: number) => void;
  onSelect?: (selection: Selection) => void;
};

function Ground({
  locked,
  tool,
  onGround,
}: {
  locked: boolean;
  tool: Tool;
  onGround?: (x: number, y: number) => void;
}) {
  return (
    <mesh
      rotation={[-Math.PI / 2, 0, 0]}
      position={[50, 0, 50]}
      onClick={(event: ThreeEvent<MouseEvent>) => {
        if (locked || tool === "select" || !onGround) return;
        event.stopPropagation();
        onGround(event.point.x, event.point.z);
      }}
    >
      <planeGeometry args={[100, 100]} />
      <meshStandardMaterial color="#151c25" />
    </mesh>
  );
}

function taskState(run: RunLog | null, index: number, time: number, releaseTime: number): TaskVisualState {
  if (!run) return releaseTime > 0 ? "waiting" : "waiting";
  const { a } = bracket(run.frames, time);
  const vis = run.frames[a]?.tv[index] || "waiting";
  if (vis === "assigned" || vis === "in_progress" || vis === "done" || vis === "missed" || vis === "impossible") {
    return vis;
  }
  return "waiting";
}

function uavState(run: RunLog | null, scenario: Scenario, index: number, time: number): {
  state: UavVisualState;
  lost: string[];
} {
  const original = scenario.uavs[index]?.capabilities.length ?? 0;
  if (!run) return { state: "healthy", lost: [] };
  const { a } = bracket(run.frames, time);
  const remaining = run.frames[a]?.uc[index] ?? [];
  const lost = (scenario.uavs[index]?.capabilities || []).filter((cap) => !remaining.includes(cap));
  if (remaining.length === 0 && original > 0) return { state: "failed", lost };
  if (lost.length) return { state: "degraded", lost };
  return { state: "healthy", lost };
}

function TaskMarker({
  state,
  selected,
  progress,
  midway,
  reassigned,
  doneAge,
}: {
  state: TaskVisualState;
  selected: boolean;
  progress: number;
  midway: boolean;
  reassigned: boolean;
  doneAge: number;
}) {
  const ring = useRef<Mesh>(null);
  useFrame(({ clock }) => {
    if (ring.current && midway) {
      const s = 1 + 0.25 * Math.sin(clock.elapsedTime * 8);
      ring.current.scale.setScalar(s);
    }
  });

  if (state === "done" && doneAge > 2) {
    return (
      <Html center distanceFactor={18} style={{ pointerEvents: "none" }}>
        <div className="font-mono text-[11px] text-emerald-400">✓</div>
      </Html>
    );
  }

  const scale = state === "done" ? 0.7 : 1;
  return (
    <group scale={scale}>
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
        <mesh>
          <octahedronGeometry args={[0.9]} />
          <meshStandardMaterial color={palette.done} />
        </mesh>
      ) : null}
      {state === "missed" ? (
        <Html center distanceFactor={18} style={{ pointerEvents: "none" }}>
          <div className="text-sm font-semibold text-rose-500">×</div>
        </Html>
      ) : null}
      {state === "impossible" ? (
        <mesh>
          <boxGeometry args={[1.6, 1.6, 1.6]} />
          <meshStandardMaterial color={palette.impossible} />
        </mesh>
      ) : null}
      {midway ? (
        <mesh ref={ring} rotation={[Math.PI / 2, 0, 0]}>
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

function UavMarker({
  state,
  selected,
  lost,
}: {
  state: UavVisualState;
  selected: boolean;
  lost: string[];
}) {
  const body = state === "failed" ? "#7f1d1d" : palette.uavBody;
  const light = state === "failed" ? palette.uavFailed : state === "degraded" ? palette.uavDegraded : palette.uavHealthy;
  return (
    <group>
      <mesh>
        <boxGeometry args={[2.2, 0.55, 2.2]} />
        <meshStandardMaterial color={body} transparent opacity={state === "failed" ? 0.55 : 1} />
      </mesh>
      <mesh position={[0, 0.42, 0]}>
        <sphereGeometry args={[0.22, 12, 12]} />
        <meshStandardMaterial color={light} emissive={light} emissiveIntensity={0.8} />
      </mesh>
      {lost.length ? (
        <Html position={[0, 1.4, 0]} center distanceFactor={16} style={{ pointerEvents: "none" }}>
          <div className="rounded-sm border border-rose-500 bg-card px-1 font-mono text-[10px] text-rose-400">
            −{lost.join(" −")}
          </div>
        </Html>
      ) : null}
      {selected ? (
        <mesh rotation={[Math.PI / 2, 0, 0]}>
          <torusGeometry args={[1.8, 0.06, 8, 24]} />
          <meshBasicMaterial color="#e6ebf0" />
        </mesh>
      ) : null}
    </group>
  );
}

function Actors({
  scenario,
  run,
  time,
  selected,
  onSelect,
}: {
  scenario: Scenario;
  run: RunLog | null;
  time: number;
  selected: Selection;
  onSelect?: (selection: Selection) => void;
}) {
  const poses = useMemo(() => {
    if (!run) {
      return scenario.uavs.map((u) => u.position);
    }
    const { a, b, alpha } = bracket(run.frames, time);
    const fa = run.frames[a];
    const fb = run.frames[b];
    return scenario.uavs.map((_, i) => [
      lerp(fa.ux[i] ?? 0, fb.ux[i] ?? 0, alpha),
      lerp(fa.uy[i] ?? 0, fb.uy[i] ?? 0, alpha),
      lerp(fa.uz[i] ?? 0, fb.uz[i] ?? 0, alpha),
    ]);
  }, [run, scenario, time]);

  const started = useMemo(() => {
    const map: Record<number, number> = {};
    const released: Record<number, number> = {};
    const reassigned: Record<number, number> = {};
    const completed: Record<number, number> = {};
    if (!run) return { map, released, reassigned, completed };
    for (const ev of run.events) {
      if (ev.t > time) break;
      if (ev.type === "started") map[ev.task] = ev.t;
      if (ev.type === "released") released[ev.task] = ev.t;
      if (ev.type === "reassigned") reassigned[ev.task] = ev.t;
      if (ev.type === "completed") completed[ev.task] = ev.t;
    }
    return { map, released, reassigned, completed };
  }, [run, time]);

  return (
    <group>
      {poses.map((pos, i) => {
        const visual = uavState(run, scenario, i, time);
        return (
          <group
            key={`uav-${i}`}
            position={[pos[0], pos[2], pos[1]]}
            onClick={(event) => {
              event.stopPropagation();
              onSelect?.({ kind: "drone", index: i });
            }}
          >
            <UavMarker
              state={visual.state}
              selected={selected?.kind === "drone" && selected.index === i}
              lost={visual.lost}
            />
          </group>
        );
      })}
      {scenario.tasks.map((task, i) => {
        const state = taskState(run, i, time, task.releaseTime);
        const startT = started.map[i + 1];
        const progress = startT == null ? 0 : Math.max(0, Math.min(1, (time - startT) / (task.execTime || 1)));
        const releasedAt = started.released[i + 1];
        const reassignedAt = started.reassigned[i + 1];
        const doneAt = started.completed[i + 1];
        return (
          <group
            key={`task-${i}`}
            position={[task.location[0], task.location[2], task.location[1]]}
            onClick={(event) => {
              event.stopPropagation();
              onSelect?.({ kind: "task", index: i });
            }}
          >
            <TaskMarker
              state={state}
              selected={selected?.kind === "task" && selected.index === i}
              progress={progress}
              midway={releasedAt != null && (task.releaseTime || 0) > 0 && time - releasedAt < 2.5}
              reassigned={reassignedAt != null && time - reassignedAt < 4}
              doneAge={doneAt == null ? 0 : time - doneAt}
            />
          </group>
        );
      })}
    </group>
  );
}

export function MissionCanvas({
  scenario,
  run,
  time,
  tool,
  selected,
  locked,
  label,
  onGround,
  onSelect,
}: MissionCanvasProps) {
  return (
    <div className="relative h-full min-h-0 w-full">
      <div className="pointer-events-none absolute top-2 left-2 z-10 rounded-md border border-border bg-card px-2 py-1 font-mono text-[11px] tabular-nums">
        {label}
      </div>
      <Canvas camera={{ position: [50, 78, 128], fov: 42 }} gl={{ antialias: true }}>
        <color attach="background" args={["#0f141b"]} />
        <ambientLight intensity={0.6} />
        <directionalLight position={[30, 60, 20]} intensity={1.05} />
        <Ground locked={locked || Boolean(run)} tool={tool} onGround={onGround} />
        <gridHelper args={[100, 20, "#2a3544", "#1c2530"]} position={[50, 0.02, 50]} />
        <Actors scenario={scenario} run={run} time={time} selected={selected} onSelect={onSelect} />
        <OrbitControls enableDamping makeDefault target={[50, 0, 50]} />
      </Canvas>
    </div>
  );
}
