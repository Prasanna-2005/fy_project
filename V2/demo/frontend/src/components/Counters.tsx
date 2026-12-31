import { useEffect, useRef, useState } from "react";
import { motion } from "framer-motion";
import { Info } from "lucide-react";

import { HoverCard, HoverCardContent, HoverCardTrigger } from "@/components/ui/hover-card";
import { palette } from "@/lib/palette";
import type { LiveCounts, RunLog } from "@/lib/types";

const TIPS = {
  completed: "Tasks finished before their deadline.",
  missed: "Tasks that could have been done but were not finished by their deadline.",
  impossible:
    "No drone carrying the needed payload could finish it even with nothing else to do (static feasibility bound: may still miss its deadline under contention).",
  open: "Released tasks not finished yet and deadline not passed.",
  unfinished: "Tasks still open when the 250 s mission clock stopped.",
  reassignments: "A task moved from one drone to another during recovery.",
  midMission: "First assignment of a task that appeared after the mission started (not a recovery action).",
  recoveryAssign: "A task that had lost its drone and was given a new one during recovery.",
  unassigned: "Tasks currently with no drone.",
} as const;

const EMPTY: LiveCounts = {
  completed: 0,
  missed: 0,
  impossible: 0,
  unfinished: 0,
  reassignments: 0,
  midMission: 0,
  recoveryAssign: 0,
  unassigned: 0,
};

function AnimatedNumber({ value }: { value: number }) {
  const [shown, setShown] = useState(value);
  const [flash, setFlash] = useState(false);
  const from = useRef(value);

  useEffect(() => {
    const start = from.current;
    const delta = value - start;
    if (delta === 0) {
      setShown(value);
      return;
    }
    setFlash(true);
    const started = performance.now();
    let frame = 0;
    const tick = (now: number) => {
      const t = Math.min(1, (now - started) / 280);
      const next = Math.round(start + delta * t);
      setShown(next);
      from.current = next;
      if (t < 1) frame = requestAnimationFrame(tick);
      else {
        from.current = value;
        setShown(value);
      }
    };
    frame = requestAnimationFrame(tick);
    const timer = window.setTimeout(() => setFlash(false), 320);
    return () => {
      cancelAnimationFrame(frame);
      window.clearTimeout(timer);
      from.current = value;
      setShown(value);
    };
  }, [value]);

  return (
    <motion.span
      animate={{ color: flash ? "#3b82f6" : "#e6ebf0" }}
      className="font-mono text-xl leading-none tabular-nums"
    >
      {shown}
    </motion.span>
  );
}

function Metric({
  label,
  value,
  tip,
  delta,
}: {
  label: string;
  value: number;
  tip: string;
  delta?: number;
}) {
  return (
    <div className="rounded-md border border-border px-2 py-1.5">
      <div className="flex items-center gap-1 text-[11px] text-muted-foreground">
        <span className="whitespace-nowrap">{label}</span>
        <HoverCard openDelay={80} closeDelay={80}>
          <HoverCardTrigger asChild>
            <button type="button" className="text-muted-foreground" aria-label={`${label} explanation`} title={tip}>
              <Info className="size-3" />
            </button>
          </HoverCardTrigger>
          <HoverCardContent side="left" className="max-w-[240px] text-left text-xs">
            {tip}
          </HoverCardContent>
        </HoverCard>
      </div>
      <div className="mt-1 flex items-baseline justify-between gap-2">
        <AnimatedNumber value={value} />
        {delta != null && delta !== 0 ? (
          <span className="font-mono text-[11px] tabular-nums text-primary">
            {delta > 0 ? `+${delta}` : delta}
          </span>
        ) : null}
      </div>
    </div>
  );
}

function ProgressBar({ counts }: { counts: LiveCounts }) {
  const total = Math.max(1, counts.completed + counts.missed + counts.impossible + counts.unfinished);
  const parts = [
    { key: "done", value: counts.completed, color: palette.done },
    { key: "missed", value: counts.missed, color: palette.missed },
    { key: "impossible", value: counts.impossible, color: palette.impossible },
    { key: "open", value: counts.unfinished, color: palette.waiting },
  ];
  return (
    <div className="flex h-1.5 overflow-hidden rounded-sm bg-muted">
      {parts.map((part) => (
        <div key={part.key} style={{ width: `${(part.value / total) * 100}%`, background: part.color }} />
      ))}
    </div>
  );
}

function RunCard({
  title,
  counts,
  finished,
  compare,
}: {
  title: string;
  counts: LiveCounts;
  finished: boolean;
  compare?: LiveCounts;
}) {
  const delta = (key: keyof LiveCounts) => (compare ? counts[key] - compare[key] : undefined);
  return (
    <div className="space-y-2 rounded-md border border-border p-2">
      <div className="text-xs font-medium">{title}</div>
      <ProgressBar counts={counts} />
      <div>
        <div className="mb-1 text-[10px] tracking-wide text-muted-foreground uppercase">Outcome</div>
        <div className="grid grid-cols-1 gap-1">
          <Metric label="Completed" value={counts.completed} tip={TIPS.completed} delta={delta("completed")} />
          <Metric label="Deadline missed" value={counts.missed} tip={TIPS.missed} delta={delta("missed")} />
          <Metric label="Impossible" value={counts.impossible} tip={TIPS.impossible} delta={delta("impossible")} />
          <Metric
            label={finished ? "Unfinished" : "Open"}
            value={counts.unfinished}
            tip={finished ? TIPS.unfinished : TIPS.open}
            delta={delta("unfinished")}
          />
        </div>
      </div>
      <div>
        <div className="mb-1 text-[10px] tracking-wide text-muted-foreground uppercase">Allocation</div>
        <div className="grid grid-cols-1 gap-1">
          <Metric label="Reassignments" value={counts.reassignments} tip={TIPS.reassignments} delta={delta("reassignments")} />
          <Metric
            label="Mid-mission assignments"
            value={counts.midMission}
            tip={TIPS.midMission}
            delta={delta("midMission")}
          />
          <Metric
            label="Recovery assignments"
            value={counts.recoveryAssign}
            tip={TIPS.recoveryAssign}
            delta={delta("recoveryAssign")}
          />
          <Metric label="Unassigned now" value={counts.unassigned} tip={TIPS.unassigned} delta={delta("unassigned")} />
        </div>
      </div>
    </div>
  );
}

export function Counters({
  bdtr,
  star,
  bdtrCounts,
  starCounts,
  finished,
}: {
  bdtr?: RunLog;
  star?: RunLog;
  bdtrCounts: LiveCounts;
  starCounts: LiveCounts;
  finished: boolean;
}) {
  const both = Boolean(bdtr && star);
  return (
    <div className={`grid gap-2 ${both ? "grid-cols-2" : "grid-cols-1"}`}>
      {bdtr || !star ? (
        <RunCard title="BDTR" counts={bdtr ? bdtrCounts : EMPTY} finished={finished} compare={both ? starCounts : undefined} />
      ) : null}
      {star ? (
        <RunCard title="STAR" counts={starCounts} finished={finished} compare={both ? bdtrCounts : undefined} />
      ) : null}
    </div>
  );
}
