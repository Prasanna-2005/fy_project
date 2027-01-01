import { useMemo } from "react";
import * as THREE from "three";

const vertex = `
varying vec2 vUv;
void main() {
  vUv = uv;
  gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0);
}
`;

const fragment = `
varying vec2 vUv;
void main() {
  vec2 p = vUv * 20.0;
  vec2 g = abs(fract(p - 0.5) - 0.5) / fwidth(p);
  float line = 1.0 - min(min(g.x, g.y), 1.0);
  float fade = smoothstep(0.0, 0.18, vUv.x) * smoothstep(0.0, 0.18, vUv.y)
    * smoothstep(0.0, 0.18, 1.0 - vUv.x) * smoothstep(0.0, 0.18, 1.0 - vUv.y);
  vec3 base = vec3(0.030, 0.042, 0.058);
  vec3 grid = vec3(0.105, 0.135, 0.175);
  gl_FragColor = vec4(mix(base, grid, line * fade * 0.9), 1.0);
  #include <colorspace_fragment>
}
`;

export function Ground({
  locked,
  tool,
  onGround,
}: {
  locked: boolean;
  tool: string;
  onGround?: (x: number, y: number) => void;
}) {
  const material = useMemo(
    () =>
      new THREE.ShaderMaterial({
        vertexShader: vertex,
        fragmentShader: fragment,
      }),
    [],
  );

  return (
    <mesh
      rotation={[-Math.PI / 2, 0, 0]}
      position={[50, 0, 50]}
      onClick={(event) => {
        if (locked || tool === "select" || !onGround) return;
        event.stopPropagation();
        onGround(event.point.x, event.point.z);
      }}
    >
      <planeGeometry args={[100, 100]} />
      <primitive object={material} attach="material" />
    </mesh>
  );
}
