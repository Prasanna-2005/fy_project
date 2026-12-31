import { Canvas, type ThreeEvent } from "@react-three/fiber";
import { OrbitControls } from "@react-three/drei";
import { useMemo } from "react";

import { bracket, lerp } from "@/lib/log";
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
      return {
        uavs: scenario.uavs.map((u) => u.position),
        tasks: scenario.tasks.map((t) => t.location),
        tv: scenario.tasks.map(() => "waiting"),
      };
    }
    const { a, b, alpha } = bracket(run.frames, time);
    const fa = run.frames[a];
    const fb = run.frames[b];
    return {
      uavs: scenario.uavs.map((_, i) => [
        lerp(fa.ux[i] ?? 0, fb.ux[i] ?? 0, alpha),
        lerp(fa.uy[i] ?? 0, fb.uy[i] ?? 0, alpha),
        lerp(fa.uz[i] ?? 0, fb.uz[i] ?? 0, alpha),
      ]),
      tasks: scenario.tasks.map((t) => t.location),
      tv: fa.tv,
    };
  }, [run, scenario, time]);

  return (
    <group>
      {poses.uavs.map((pos, i) => (
        <mesh
          key={`uav-${i}`}
          position={[pos[0], pos[2], pos[1]]}
          onClick={(event) => {
            event.stopPropagation();
            onSelect?.({ kind: "drone", index: i });
          }}
        >
          <boxGeometry args={[2.2, 0.6, 2.2]} />
          <meshStandardMaterial color={selected?.kind === "drone" && selected.index === i ? "#3b82f6" : "#dbe4ee"} />
        </mesh>
      ))}
      {poses.tasks.map((pos, i) => (
        <mesh
          key={`task-${i}`}
          position={[pos[0], pos[2], pos[1]]}
          onClick={(event) => {
            event.stopPropagation();
            onSelect?.({ kind: "task", index: i });
          }}
        >
          <octahedronGeometry args={[1.1]} />
          <meshStandardMaterial color={taskColor(poses.tv[i] || "waiting")} />
        </mesh>
      ))}
    </group>
  );
}

function taskColor(state: string) {
  if (state === "assigned") return "#3b82f6";
  if (state === "in_progress") return "#60a5fa";
  if (state === "done") return "#22c55e";
  if (state === "missed") return "#e11d48";
  if (state === "impossible") return "#6b7280";
  return "#64748b";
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
