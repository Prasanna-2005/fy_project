import { useRef, useState } from "react";

export type TimelineMark = { t: number; kind: "loss" | "reassign"; title: string };

function groupMarks(marks: TimelineMark[]): TimelineMark[] {
  const grouped = new Map<string, TimelineMark>();
  for (const mark of marks) {
    const key = `${mark.kind}-${mark.t}`;
    const existing = grouped.get(key);
    if (!existing) {
      grouped.set(key, { ...mark });
    } else if (!existing.title.includes(mark.title)) {
      existing.title = `${existing.title}; ${mark.title}`;
    }
  }
  return [...grouped.values()];
}

export function Timeline({
  time,
  tEnd,
  marks,
  disabled,
  onSeek,
}: {
  time: number;
  tEnd: number;
  marks: TimelineMark[];
  disabled: boolean;
  onSeek: (t: number) => void;
}) {
  const track = useRef<HTMLDivElement>(null);
  const [hover, setHover] = useState<{ x: number; text: string } | null>(null);
  const pct = (t: number) => Math.max(0, Math.min(100, (t / Math.max(1e-6, tEnd)) * 100));

  const seekFromPointer = (clientX: number) => {
    const el = track.current;
    if (!el || disabled) return;
    const rect = el.getBoundingClientRect();
    const ratio = Math.max(0, Math.min(1, (clientX - rect.left) / rect.width));
    onSeek(Math.round(ratio * tEnd * 10) / 10);
  };

  return (
    <div
      ref={track}
      role="slider"
      aria-label="Mission timeline"
      aria-valuemin={0}
      aria-valuemax={tEnd}
      aria-valuenow={Math.round(time * 10) / 10}
      tabIndex={disabled ? -1 : 0}
      className={"relative flex h-8 min-w-0 flex-1 items-center outline-none " + (disabled ? "opacity-50" : "cursor-pointer")}
      onPointerDown={(event) => {
        if (disabled) return;
        event.currentTarget.setPointerCapture(event.pointerId);
        seekFromPointer(event.clientX);
      }}
      onPointerMove={(event) => {
        if (event.buttons === 1 && event.currentTarget.hasPointerCapture(event.pointerId)) seekFromPointer(event.clientX);
      }}
    >
      <div className="relative h-1.5 w-full rounded-sm bg-muted">
        <div className="absolute inset-y-0 left-0 rounded-sm bg-primary" style={{ width: pct(time) + "%" }} />
      </div>
      {groupMarks(marks).map((mark) => (
        <button
          key={mark.kind + "-" + mark.t}
          type="button"
          aria-label={mark.title}
          className={
            "absolute top-1/2 w-[3px] -translate-x-1/2 -translate-y-1/2 rounded-[1px] " +
            (mark.kind === "loss" ? "h-5 bg-red-500" : "h-3.5 bg-amber-500")
          }
          style={{ left: pct(mark.t) + "%" }}
          onPointerDown={(event) => event.stopPropagation()}
          onClick={(event) => {
            event.stopPropagation();
            onSeek(mark.t);
          }}
          onMouseEnter={(event) => {
            const rect = track.current?.getBoundingClientRect();
            setHover({ x: event.currentTarget.offsetLeft, text: mark.title });
            void rect;
          }}
          onMouseLeave={() => setHover(null)}
        />
      ))}
      <div
        className="pointer-events-none absolute top-1/2 size-3.5 -translate-x-1/2 -translate-y-1/2 rounded-full border-2 border-primary bg-background"
        style={{ left: pct(time) + "%" }}
      />
      {hover ? (
        <div
          className="pointer-events-none absolute bottom-full z-30 mb-1 -translate-x-1/2 rounded-md border border-border bg-popover px-2 py-1 font-mono text-[11px] whitespace-nowrap text-popover-foreground tabular-nums"
          style={{ left: hover.x }}
        >
          {hover.text}
        </div>
      ) : null}
    </div>
  );
}
