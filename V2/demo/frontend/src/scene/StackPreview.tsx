import { Canvas } from "@react-three/fiber";
import { OrbitControls } from "@react-three/drei";
import { Bloom, EffectComposer } from "@react-three/postprocessing";

function PreviewDrone() {
  return (
    <group position={[0, 1.2, 0]}>
      <mesh>
        <boxGeometry args={[0.7, 0.16, 0.7]} />
        <meshStandardMaterial color="#dbe4ee" />
      </mesh>
      <mesh position={[0, 0.12, 0]}>
        <sphereGeometry args={[0.08, 16, 16]} />
        <meshStandardMaterial color="#3b82f6" emissive="#3b82f6" emissiveIntensity={1.4} />
      </mesh>
    </group>
  );
}

export function StackPreview() {
  return (
    <Canvas
      camera={{ position: [4.5, 3.2, 4.5], fov: 42 }}
      gl={{ antialias: true }}
      style={{ width: "100%", height: "100%" }}
    >
      <color attach="background" args={["#0f141b"]} />
      <ambientLight intensity={0.55} />
      <directionalLight position={[4, 8, 3]} intensity={1.1} />
      <mesh rotation={[-Math.PI / 2, 0, 0]} position={[0, 0, 0]}>
        <planeGeometry args={[12, 12]} />
        <meshStandardMaterial color="#151c25" />
      </mesh>
      <gridHelper args={[12, 12, "#2a3544", "#1c2530"]} />
      <PreviewDrone />
      <OrbitControls enableDamping makeDefault />
      <EffectComposer>
        <Bloom intensity={0.25} luminanceThreshold={0.7} luminanceSmoothing={0.2} />
      </EffectComposer>
    </Canvas>
  );
}
