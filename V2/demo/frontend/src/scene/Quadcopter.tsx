import { useFrame } from "@react-three/fiber";
import { useRef } from "react";
import type { Group } from "three";

import { palette, type UavVisualState } from "@/lib/palette";

export function Quadcopter({
  state,
  spinning,
}: {
  state: UavVisualState;
  spinning: boolean;
}) {
  const rotors = useRef<Group>(null);
  useFrame((_, dt) => {
    if (!rotors.current || !spinning || state === "failed") return;
    rotors.current.children.forEach((child) => {
      child.rotation.y += dt * 18;
    });
  });

  const body = state === "failed" ? "#7f1d1d" : palette.uavBody;
  const light = state === "failed" ? palette.uavFailed : state === "degraded" ? palette.uavDegraded : palette.uavHealthy;
  const opacity = state === "failed" ? 0.55 : 1;

  return (
    <group>
      <mesh>
        <boxGeometry args={[1.5, 0.38, 1.5]} />
        <meshStandardMaterial color={body} transparent opacity={opacity} />
      </mesh>
      {[
        [1.3, 0, 1.3],
        [1.3, 0, -1.3],
        [-1.3, 0, 1.3],
        [-1.3, 0, -1.3],
      ].map((pos, i) => (
        <mesh key={i} position={pos as [number, number, number]}>
          <boxGeometry args={[1.5, 0.12, 0.18]} />
          <meshStandardMaterial color={body} transparent opacity={opacity} />
        </mesh>
      ))}
      <group ref={rotors}>
        {[
          [1.9, 0.16, 1.9],
          [1.9, 0.16, -1.9],
          [-1.9, 0.16, 1.9],
          [-1.9, 0.16, -1.9],
        ].map((pos, i) => (
          <mesh key={i} position={pos as [number, number, number]} rotation={[Math.PI / 2, 0, 0]}>
            <cylinderGeometry args={[0.7, 0.7, 0.04, 12]} />
            <meshStandardMaterial color="#94a3b8" transparent opacity={0.7} />
          </mesh>
        ))}
      </group>
      <mesh position={[0, 0.32, 0]}>
        <sphereGeometry args={[0.16, 12, 12]} />
        <meshStandardMaterial color={light} emissive={light} emissiveIntensity={1.2} />
      </mesh>
    </group>
  );
}
