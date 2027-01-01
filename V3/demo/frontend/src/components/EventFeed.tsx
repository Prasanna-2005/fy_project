import { useMemo, useState } from "react";
import {
  Check,
  CircleDot,
  Flag,
  Radio,
  RefreshCw,
  ShieldAlert,
  X,
} from "lucide-react";

import { DroneMark } from "@/components/DroneMark";
import { eventCategory, eventMessage, eventUav } from "@/lib/log";
import { palette } from "@/lib/palette";
import type { MissionEvent, MissionLog, RunKey, Selection } from "@/lib/types";

const CATS = [
  "payload_lost",
  "completed",
  "reassigned",
  "midway",
  "released",
  "assigned",
  "deadline_missed",
  "impossible",
] as const;

const CAT_COLOR: Record<string, string> = {
  payload_lost: palette.loss,
  completed: palette.done,
  reassigned: palette.reassign,
  midway: palette.midway,
  released: "#94a3b8",
  assigned: palette.assigned,
  deadline_missed: palette.missed,
  impossible: palette.impossible,
};

type FeedRow =
  | { kind: "event"; key: string; method: RunKey; algorithm: string; ev: MissionEvent; cat: string }
  | { kind: "group"; key: string; method: RunKey; algorithm: string; count: number; uavs: number; events: MissionEvent[] };

function CatIcon({ cat }: { cat: string }) {
  const color = CAT_COLOR[cat] || "#94a3b8";
  const props = { className: "size-3.5", color };
  if (cat === "payload_lost") return <ShieldAlert {...props} />;
  if (cat === "completed") return <Check {...props} />;
  if (cat === "reassigned") return <RefreshCw {...props} />;
  if (cat === "midway" || cat === "released") return <Radio {...props} />;
  if (cat === "deadline_missed") return <X {...props} />;
  if (cat === "impossible") return <Flag {...props} />;
  return <CircleDot {...props} />;
}

export function EventFeed({
  log,
  time,
  both,
  onSeek,
  onHighlight,
}: {
  log: MissionLog | null;
  time: number;
  both: boolean;
  onSeek: (t: number) => void;
  onHighlight: (selection: Selection) => void;
}) {
  const [cats, setCats] = useState<string[]>([...CATS]);
  const [methods, setMethods] = useState<RunKey[]>(["bdtr", "star"]);
  const [newestFirst, setNewestFirst] = useState(true);
  const [openGroups, setOpenGroups] = useState<Record<string, boolean>>({});
  const [scrollTop, setScrollTop] = useState(0);

  const rows = useMemo(() => {
    if (!log) return [] as FeedRow[];
    const out: FeedRow[] = [];
    for (const key of ["bdtr", "star"] as RunKey[]) {
      const run = log.runs[key];
      if (!run || (both && !methods.includes(key))) continue;
      const initial = run.events.filter(
        (ev) => Number(ev.t) === 0 && (ev.type === "assigned" || ev.type === "released"),
      );
      if (initial.length && cats.includes("assigned")) {
        const tasks = new Set(initial.filter((ev) => ev.type === "assigned").map((ev) => ev.task));
        const uavs = new Set(initial.map((ev) => eventUav(ev)).filter(Boolean));
        out.push({
          kind: "group",
          key: `${key}-init`,
          method: key,
          algorithm: run.algorithm,
          count: tasks.size,
          uavs: uavs.size,
          events: initial,
        });
        if (openGroups[`${key}-init`]) {
          initial.forEach((ev, idx) => {
            out.push({
              kind: "event",
              key: `${key}-init-${idx}`,
              method: key,
              algorithm: run.algorithm,
              ev,
              cat: eventCategory(ev),
            });
          });
        }
      }
      run.events.forEach((ev, idx) => {
        if (ev.t > time) return;
        if (Number(ev.t) === 0 && (ev.type === "assigned" || ev.type === "released")) return;
        const cat = eventCategory(ev);
        if (!cats.includes(cat) && !(ev.type === "started" && cats.includes("assigned"))) return;
        out.push({ kind: "event", key: `${key}-${idx}`, method: key, algorithm: run.algorithm, ev, cat });
      });
    }
    out.sort((a, b) => {
      const ta = a.kind === "group" ? 0 : a.ev.t;
      const tb = b.kind === "group" ? 0 : b.ev.t;
      return newestFirst ? tb - ta : ta - tb;
    });
    return out;
  }, [log, time, both, cats, methods, newestFirst, openGroups]);

  const rowH = 32;
  const start = Math.max(0, Math.floor(scrollTop / rowH) - 4);
  const visible = rows.slice(start, start + 24);

  return (
    <div className="flex min-h-0 flex-1 flex-col">
      <div className="mb-2 flex items-center justify-between gap-2">
        <h2 className="text-xs font-medium tracking-wide text-muted-foreground uppercase">Event feed</h2>
        <button
          type="button"
          className="h-6 rounded-md border border-border px-1.5 text-[10px]"
          onClick={() => setNewestFirst((value) => !value)}
        >
          {newestFirst ? "Newest first" : "Oldest first"}
        </button>
      </div>
      {both ? (
        <div className="mb-2 flex gap-1">
          {(["bdtr", "star"] as RunKey[]).map((key) => (
            <button
              key={key}
              type="button"
              className={`h-6 rounded-md border px-1.5 text-[10px] ${
                methods.includes(key) ? "border-primary text-foreground" : "border-border text-muted-foreground"
              }`}
              onClick={() =>
                setMethods((current) =>
                  current.includes(key) ? current.filter((item) => item !== key) : [...current, key],
                )
              }
            >
              {key.toUpperCase()}
            </button>
          ))}
        </div>
      ) : null}
      <div className="mb-2 flex flex-wrap gap-1">
        {CATS.map((cat) => (
          <button
            key={cat}
            type="button"
            title={cat.replace("_", " ")}
            className={`inline-flex h-6 items-center rounded-md border px-1.5 ${
              cats.includes(cat) ? "border-primary" : "border-border opacity-50"
            }`}
            onClick={() =>
              setCats((current) => (current.includes(cat) ? current.filter((item) => item !== cat) : [...current, cat]))
            }
          >
            <CatIcon cat={cat} />
          </button>
        ))}
      </div>
      <div
        className="min-h-0 flex-1 overflow-auto"
        onScroll={(event) => setScrollTop(event.currentTarget.scrollTop)}
      >
        <div style={{ height: rows.length * rowH, position: "relative" }}>
          {visible.map((row, i) => {
            const top = (start + i) * rowH;
            if (row.kind === "group") {
              const open = openGroups[row.key];
              return (
                <div key={row.key} className="absolute right-0 left-0" style={{ top, height: rowH }}>
                  <button
                    type="button"
                    className="flex h-8 w-full items-center gap-2 rounded-md border border-border px-2 text-left text-xs"
                    onClick={() => setOpenGroups((current) => ({ ...current, [row.key]: !open }))}
                  >
                    <span className="font-mono tabular-nums text-muted-foreground">0.0s</span>
                    {both ? <span className="text-muted-foreground">{row.algorithm}</span> : null}
                    <span>
                      Initial allocation: {row.count} tasks to {row.uavs} UAVs
                    </span>
                  </button>
                </div>
              );
            }
            const uav = eventUav(row.ev);
            return (
              <button
                key={row.key}
                type="button"
                className="absolute right-0 left-0 flex h-8 items-center gap-2 rounded-md border border-border px-2 text-left text-xs"
                style={{ top, color: CAT_COLOR[row.cat] }}
                onClick={() => {
                  onSeek(row.ev.t);
                  if (row.ev.task > 0) onHighlight({ kind: "task", index: row.ev.task - 1 });
                  else if (uav > 0) onHighlight({ kind: "drone", index: uav - 1 });
                }}
              >
                <span className="w-10 font-mono tabular-nums text-muted-foreground">{row.ev.t.toFixed(1)}s</span>
                <CatIcon cat={row.cat} />
                {uav ? (
                  <span className="inline-flex items-center gap-1 rounded-sm bg-muted px-1 font-mono text-[10px] text-foreground">
                    <DroneMark className="size-3" />
                    UAV-{uav}
                  </span>
                ) : (
                  <span className="text-muted-foreground">Mission</span>
                )}
                {both ? <span className="text-muted-foreground">{row.algorithm}</span> : null}
                <span className="truncate text-foreground">{eventMessage(row.ev)}</span>
              </button>
            );
          })}
        </div>
      </div>
    </div>
  );
}
