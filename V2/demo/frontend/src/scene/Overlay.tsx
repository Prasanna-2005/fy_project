/* eslint-disable react-hooks/immutability -- overlay positions are written straight to DOM nodes each frame */
import { useFrame, useThree } from "@react-three/fiber";
import { useMemo, useRef, type RefObject } from "react";
import * as THREE from "three";

import {
  TaskAssignedIcon,
  TaskDoneIcon,
  TaskImpossibleIcon,
  TaskMissedIcon,
  TaskWaitingIcon,
} from "@/components/StateIcons";
import { palette, type TaskVisualState } from "@/lib/palette";

export type TaskOverlayItem = {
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
  pos: [number, number, number];
};

export type UavOverlayItem = {
  pos: [number, number, number];
  lost: string[];
};

export type OverlayData = { uavs: UavOverlayItem[]; tasks: TaskOverlayItem[] };

type Slot = { dx: number; dy: number };

// Candidate offsets (px) of the label-block centre relative to the drone anchor, in preference order.
const CANDIDATES: Slot[] = [
  { dx: 0, dy: -24 },
  { dx: 0, dy: 26 },
  { dx: 44, dy: -18 },
  { dx: -44, dy: -18 },
  { dx: 48, dy: 12 },
  { dx: -48, dy: 12 },
  { dx: 0, dy: -46 },
  { dx: 0, dy: 48 },
  { dx: 62, dy: -36 },
  { dx: -62, dy: -36 },
  { dx: 66, dy: 30 },
  { dx: -66, dy: 30 },
  { dx: 0, dy: -68 },
  { dx: 0, dy: 70 },
];

const LABEL_W = 46;
const LABEL_H = 18;
const BADGE_H = 17;

type Rect = { x0: number; y0: number; x1: number; y1: number };

function overlaps(a: Rect, b: Rect, pad = 2) {
  return a.x0 - pad < b.x1 && a.x1 + pad > b.x0 && a.y0 - pad < b.y1 && a.y1 + pad > b.y0;
}

function blockSize(lost: number) {
  return { w: lost ? 74 : LABEL_W, h: LABEL_H + (lost ? BADGE_H + 2 : 0) };
}

function rectFor(ax: number, ay: number, slot: Slot, lost: number): Rect {
  const { w, h } = blockSize(lost);
  const cx = ax + slot.dx;
  // Keep the block's near edge anchored: when placed below, the top of the block starts at the offset.
  const cy = ay + slot.dy + (slot.dy > 0 ? (h - LABEL_H) / 2 : -(h - LABEL_H) / 2);
  return { x0: cx - w / 2, y0: cy - h / 2, x1: cx + w / 2, y1: cy + h / 2 };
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

export function TaskGlyph({ item }: { item: TaskOverlayItem }) {
  const { state, doneAge, missedAge, midway, midwayAge, reassigned, selected, hovered } = item;
  const settledDone = state === "done" && doneAge > 2;
  const size = settledDone ? 11 : state === "done" ? Math.max(11, 18 - doneAge * 3.5) : 18;
  const scale = hovered ? 1.3 : 1;
  return (
    <div className="relative" style={{ width: size, height: size, transform: "scale(" + scale + ")" }}>
      {midway ? (
        <span
          className="absolute rounded-full border-2"
          style={{ inset: -6 - midwayAge * 5, borderColor: palette.midway, opacity: Math.max(0, 1 - midwayAge / 2.5) }}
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
      {state === "in_progress" ? <ProgressDiamond progress={item.progress} /> : null}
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
          {item.label}
        </span>
      ) : null}
    </div>
  );
}

/** React-rendered overlay (outside the WebGL canvas). Positions are written directly each frame. */
export function OverlayLayer({
  data,
  uavRefs,
  taskRefs,
  lineRefs,
}: {
  data: OverlayData;
  uavRefs: RefObject<(HTMLDivElement | null)[]>;
  taskRefs: RefObject<(HTMLDivElement | null)[]>;
  lineRefs: RefObject<(SVGLineElement | null)[]>;
}) {
  return (
    <div className="pointer-events-none absolute inset-0 z-[5] overflow-hidden">
      <svg className="absolute inset-0 h-full w-full">
        {data.uavs.map((_, i) => (
          <line
            key={"leader-" + i}
            ref={(el) => {
              lineRefs.current[i] = el;
            }}
            stroke="#64748b"
            strokeWidth={1}
            opacity={0}
          />
        ))}
      </svg>
      {data.tasks.map((task, i) => (
        <div
          key={"task-" + i}
          ref={(el) => {
            taskRefs.current[i] = el;
          }}
          className="absolute top-0 left-0"
          style={{ visibility: "hidden" }}
        >
          <div className="absolute -translate-x-1/2 -translate-y-1/2">
            <TaskGlyph item={task} />
          </div>
        </div>
      ))}
      {data.uavs.map((uav, i) => (
        <div
          key={"uav-" + i}
          ref={(el) => {
            uavRefs.current[i] = el;
          }}
          className="absolute top-0 left-0 flex flex-col items-center gap-0.5"
          style={{ visibility: "hidden" }}
        >
          <div className="rounded-sm border border-border bg-card/90 px-1 font-mono text-[10px] leading-4 whitespace-nowrap text-foreground tabular-nums">
            UAV-{i + 1}
          </div>
          {uav.lost.length ? (
            <div
              className="rounded-sm border px-1 font-mono text-[10px] leading-4 whitespace-nowrap"
              style={{ borderColor: palette.loss, color: "#fda4af", background: "#1a0d12" }}
            >
              −{uav.lost.join(" −")}
            </div>
          ) : null}
        </div>
      ))}
    </div>
  );
}

export function OverlayProjector({
  data,
  uavRefs,
  taskRefs,
  lineRefs,
}: {
  data: OverlayData;
  uavRefs: RefObject<(HTMLDivElement | null)[]>;
  taskRefs: RefObject<(HTMLDivElement | null)[]>;
  lineRefs: RefObject<(SVGLineElement | null)[]>;
}) {
  const { camera, size } = useThree();
  const slots = useRef<number[]>([]);
  const v = useMemo(() => new THREE.Vector3(), []);

  useFrame(() => {
    const W = size.width;
    const H = size.height;
    const project = (p: [number, number, number]) => {
      v.set(p[0], p[1], p[2]).project(camera);
      return { x: ((v.x + 1) / 2) * W, y: ((1 - v.y) / 2) * H, behind: v.z > 1 };
    };

    data.tasks.forEach((task, i) => {
      const el = taskRefs.current[i];
      if (!el) return;
      const s = project(task.pos);
      el.style.visibility = s.behind ? "hidden" : "visible";
      el.style.transform = "translate(" + s.x.toFixed(1) + "px," + s.y.toFixed(1) + "px)";
    });

    const anchors = data.uavs.map((u) => project([u.pos[0], u.pos[1] + 1.2, u.pos[2]]));
    const placed: Rect[] = [];
    // Reserve space around each drone body so labels don't sit on top of drones.
    anchors.forEach((a) => placed.push({ x0: a.x - 12, y0: a.y - 10, x1: a.x + 12, y1: a.y + 10 }));

    const order = data.uavs.map((_, i) => i);
    for (const i of order) {
      const a = anchors[i];
      const el = uavRefs.current[i];
      const line = lineRefs.current[i];
      if (!el) continue;
      if (a.behind) {
        el.style.visibility = "hidden";
        if (line) line.setAttribute("opacity", "0");
        continue;
      }
      const lost = data.uavs[i].lost.length;
      const prev = slots.current[i];
      const candidates = CANDIDATES.map((_, k) => k);
      if (prev != null) {
        // Hysteresis: keep the previous slot first if it is still free.
        candidates.splice(candidates.indexOf(prev), 1);
        candidates.unshift(prev);
      }
      let chosen = candidates[0];
      let chosenRect = rectFor(a.x, a.y, CANDIDATES[chosen], lost);
      let found = false;
      for (const k of candidates) {
        const rect = rectFor(a.x, a.y, CANDIDATES[k], lost);
        const offscreen = rect.x0 < 2 || rect.y0 < 2 || rect.x1 > W - 2 || rect.y1 > H - 2;
        if (offscreen && k !== prev) continue;
        if (!placed.some((p) => overlaps(rect, p))) {
          chosen = k;
          chosenRect = rect;
          found = true;
          break;
        }
      }
      if (!found) {
        chosen = prev ?? 0;
        chosenRect = rectFor(a.x, a.y, CANDIDATES[chosen], lost);
      }
      slots.current[i] = chosen;
      placed.push(chosenRect);

      const cx = (chosenRect.x0 + chosenRect.x1) / 2;
      const cy = (chosenRect.y0 + chosenRect.y1) / 2;
      el.style.visibility = "visible";
      el.style.transform = "translate(" + cx.toFixed(1) + "px," + cy.toFixed(1) + "px) translate(-50%,-50%)";
      if (line) {
        const dist = Math.hypot(cx - a.x, cy - a.y);
        if (dist > 34) {
          // Leader from drone anchor to the nearest edge of the label block.
          const tx = Math.max(chosenRect.x0, Math.min(a.x, chosenRect.x1));
          const ty = Math.max(chosenRect.y0, Math.min(a.y, chosenRect.y1));
          line.setAttribute("x1", a.x.toFixed(1));
          line.setAttribute("y1", a.y.toFixed(1));
          line.setAttribute("x2", tx.toFixed(1));
          line.setAttribute("y2", ty.toFixed(1));
          line.setAttribute("opacity", "0.7");
        } else {
          line.setAttribute("opacity", "0");
        }
      }
    }
  });
  return null;
}
