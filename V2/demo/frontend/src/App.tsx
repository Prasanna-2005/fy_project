import { useEffect, useMemo, useRef, useState } from "react";
import { AnimatePresence, motion } from "framer-motion";
import {
  AlertTriangle,
  FolderOpen,
  ListTree,
  Loader2,
  Map,
  Pause,
  Play,
  RotateCcw,
  SkipBack,
  SkipForward,
  Wrench,
} from "lucide-react";

import { DroneMark } from "@/components/DroneMark";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { ScrollArea } from "@/components/ui/scroll-area";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import { Switch } from "@/components/ui/switch";
import { ToggleGroup, ToggleGroupItem } from "@/components/ui/toggle-group";
import {
  clamp,
  eventCategory,
  eventMessage,
  eventUav,
  liveCounts,
  normalizeLog,
  round1,
  scenarioFromLog,
} from "@/lib/log";
import { buildPreset, CAPABILITIES, emptyScenario, T_END } from "@/lib/preset";
import type { LiveCounts, Method, MissionEvent, MissionLog, RunKey, Scenario, Selection, Tool } from "@/lib/types";
import { MissionCanvas } from "@/scene/MissionCanvas";

const SPEEDS = [0.5, 1, 2, 4, 8];
const FEED_CATS = [
  "payload_lost",
  "completed",
  "reassigned",
  "midway",
  "released",
  "assigned",
  "deadline_missed",
  "impossible",
] as const;

const EMPTY_COUNTS: LiveCounts = {
  completed: 0,
  missed: 0,
  impossible: 0,
  unfinished: 0,
  reassignments: 0,
  midMission: 0,
  recoveryAssign: 0,
  unassigned: 0,
};

export function App() {
  const fileRef = useRef<HTMLInputElement>(null);
  const lastTs = useRef(0);
  const [scenario, setScenario] = useState<Scenario>(emptyScenario);
  const [tool, setTool] = useState<Tool>("drone");
  const [selected, setSelected] = useState<Selection>(null);
  const [presetOn, setPresetOn] = useState(false);
  const [seed, setSeed] = useState(7);
  const [method, setMethod] = useState<Method>("both");
  const [log, setLog] = useState<MissionLog | null>(null);
  const [playing, setPlaying] = useState(false);
  const [speed, setSpeed] = useState(4);
  const [time, setTime] = useState(0);
  const [running, setRunning] = useState(false);
  const [status, setStatus] = useState("Ready. Build a scenario or turn on the demo preset.");
  const [sidebarOpen, setSidebarOpen] = useState(true);
  const [failUav, setFailUav] = useState("1");
  const [failCap, setFailCap] = useState("Camera");
  const [failTime, setFailTime] = useState("80");
  const [feedCats, setFeedCats] = useState<string[]>([...FEED_CATS]);
  const [feedMethods, setFeedMethods] = useState<RunKey[]>(["bdtr", "star"]);

  const playbackScenario = scenarioFromLog(log, scenario);
  const both = Boolean(log?.runs.bdtr && log?.runs.star);
  const tEnd = log?.scenario.tEnd ?? scenario.tEnd ?? T_END;
  const finished = Boolean(log) && time >= tEnd - 1e-6;

  useEffect(() => {
    fetch("/api/status")
      .then((response) => response.json() as Promise<{ backend?: string }>)
      .then((payload) => {
        setStatus(payload.backend === "matlab-engine" ? "Ready" : "Ready (slow mode)");
      })
      .catch(() => setStatus("Mission server unavailable. Open the demo using its start script."));
  }, []);

  useEffect(() => {
    let frame = 0;
    const loop = (ts: number) => {
      if (playing && log) {
        if (!lastTs.current) lastTs.current = ts;
        const dt = (ts - lastTs.current) / 1000;
        lastTs.current = ts;
        setTime((current) => {
          const next = Math.min(log.scenario.tEnd, current + dt * speed);
          if (next >= log.scenario.tEnd) setPlaying(false);
          return next;
        });
      } else {
        lastTs.current = 0;
      }
      frame = requestAnimationFrame(loop);
    };
    frame = requestAnimationFrame(loop);
    return () => cancelAnimationFrame(frame);
  }, [playing, log, speed]);

  const failCaps = useMemo(() => {
    const caps = new Set<string>();
    scenario.uavs.forEach((uav) => uav.capabilities.forEach((cap) => caps.add(cap)));
    return caps.size ? [...caps] : CAPABILITIES;
  }, [scenario.uavs]);

  function exitPlayback() {
    setLog(null);
    setPlaying(false);
    setTime(0);
  }

  function applyPreset(nextSeed = seed) {
    setScenario(buildPreset(nextSeed));
    setSelected(null);
    exitPlayback();
    setStatus(`Preset seed ${nextSeed}: 5 drones, 25 tasks. Pick a method and press Run.`);
  }

  function resetSetup() {
    setPresetOn(false);
    setScenario(emptyScenario());
    setSelected(null);
    exitPlayback();
    setStatus("Ready. Build a scenario or turn on the demo preset.");
  }

  function addOnGround(x: number, y: number) {
    if (log || presetOn) return;
    const gx = clamp(x, 4, 96);
    const gy = clamp(y, 4, 96);
    setScenario((current) => {
      if (tool === "drone") {
        const i = current.uavs.length + 1;
        return {
          ...current,
          uavs: [
            ...current.uavs,
            { name: `UAV${i}`, position: [round1(gx), round1(gy), 10], capabilities: ["Camera", "Thermal"], speed: 5 },
          ],
        };
      }
      if (tool === "task") {
        const i = current.tasks.length + 1;
        return {
          ...current,
          tasks: [
            ...current.tasks,
            {
              name: `Task${i}`,
              location: [round1(gx), round1(gy), 8],
              requiredCap: i % 2 ? "Camera" : "Thermal",
              execTime: 20,
              priority: 2,
              releaseTime: 0,
              deadline: 220,
            },
          ],
        };
      }
      return current;
    });
  }

  function scheduleFailure() {
    if (presetOn || !scenario.uavs.length) return;
    const fail = {
      uavIndex: Number(failUav),
      capability: failCap,
      changeTime: clamp(Number(failTime), 0, T_END),
    };
    setScenario((current) => {
      const payloadFailures = [...current.payloadFailures, fail];
      return { ...current, payloadFailures, capabilityChanges: payloadFailures };
    });
  }

  function deleteFailure(index: number) {
    if (presetOn) return;
    setScenario((current) => {
      const payloadFailures = current.payloadFailures.filter((_, i) => i !== index);
      return { ...current, payloadFailures, capabilityChanges: payloadFailures };
    });
  }

  function deleteSelected() {
    if (!selected || presetOn) return;
    setScenario((current) => {
      if (selected.kind === "drone") {
        const uavs = current.uavs.filter((_, i) => i !== selected.index);
        const payloadFailures = current.payloadFailures
          .filter((fail) => fail.uavIndex !== selected.index + 1)
          .map((fail) => ({
            ...fail,
            uavIndex: fail.uavIndex > selected.index + 1 ? fail.uavIndex - 1 : fail.uavIndex,
          }));
        return { ...current, uavs, payloadFailures, capabilityChanges: payloadFailures };
      }
      return { ...current, tasks: current.tasks.filter((_, i) => i !== selected.index) };
    });
    setSelected(null);
  }

  async function runSimulation() {
    if (!scenario.uavs.length || !scenario.tasks.length) {
      setStatus("Add at least one drone and one task, or turn on the demo preset.");
      return;
    }
    setRunning(true);
    setStatus("Running mission simulation…");
    try {
      const response = await fetch("/run", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          method,
          scenario: {
            ...scenario,
            capabilityChanges: scenario.payloadFailures || scenario.capabilityChanges || [],
          },
        }),
      });
      const data = (await response.json()) as MissionLog & { error?: string };
      if (!response.ok) throw new Error(data.error || "Mission simulation failed. See the server log for details.");
      setLog(normalizeLog(data));
      setTime(0);
      setPlaying(true);
      setStatus("Replaying mission");
    } catch (error) {
      setStatus(error instanceof Error ? error.message : String(error));
    } finally {
      setRunning(false);
    }
  }

  async function loadReplayFile(file: File) {
    try {
      const data = JSON.parse(await file.text()) as MissionLog;
      if (!data?.runs || !data.scenario) throw new Error("Saved replay is missing scenario or runs.");
      const normalized = normalizeLog(data);
      setLog(normalized);
      setScenario(scenarioFromLog(normalized, scenario));
      setTime(0);
      setPlaying(true);
      setStatus("Replaying saved mission");
    } catch (error) {
      setStatus(error instanceof Error ? error.message : String(error));
    }
  }

  const marks = useMemo(() => {
    if (!log) return [];
    const items: { t: number; kind: "loss" | "reassign"; title: string }[] = [];
    for (const key of ["bdtr", "star"] as RunKey[]) {
      const run = log.runs[key];
      if (!run) continue;
      for (const ev of run.events) {
        if (ev.t > time) continue;
        if (ev.type === "payload_lost") {
          items.push({
            t: ev.t,
            kind: "loss",
            title: `${run.algorithm}: UAV-${ev.uav} lost ${ev.payload || "payload"} at t=${ev.t}s`,
          });
        }
        if (ev.type === "reassigned" && ev.from > 0 && ev.to > 0 && ev.from !== ev.to) {
          items.push({
            t: ev.t,
            kind: "reassign",
            title: `${run.algorithm}: T${ev.task} UAV-${ev.from} → UAV-${ev.to} at t=${ev.t}s`,
          });
        }
      }
    }
    return items;
  }, [log, time]);

  const feed = useMemo(() => {
    if (!log) return [];
    const rows: { key: string; method: RunKey; algorithm: string; ev: MissionEvent; cat: string }[] = [];
    for (const key of ["bdtr", "star"] as RunKey[]) {
      const run = log.runs[key];
      if (!run || (both && !feedMethods.includes(key))) continue;
      run.events.forEach((ev, idx) => {
        if (ev.t > time) return;
        const cat = eventCategory(ev);
        if (!feedCats.includes(cat) && !(ev.type === "started" && feedCats.includes("assigned"))) return;
        rows.push({ key: `${key}-${idx}-${ev.t}-${ev.type}`, method: key, algorithm: run.algorithm, ev, cat });
      });
    }
    return rows.sort((a, b) => a.ev.t - b.ev.t);
  }, [log, time, both, feedCats, feedMethods]);

  return (
    <div className="flex h-full flex-col bg-background text-foreground">
      <header className="flex min-h-14 shrink-0 flex-wrap items-center gap-2 border-b border-border px-3 py-2">
        <div className="flex min-w-0 items-center gap-2 pr-2">
          <DroneMark className="size-7 shrink-0 text-foreground" />
          <div className="min-w-0">
            <h1 className="truncate text-sm font-semibold tracking-tight">Multi-UAV Task Recovery</h1>
            <p className="hidden truncate text-[11px] text-muted-foreground lg:block">BDTR baseline vs STAR reallocation · Mission replay</p>
          </div>
        </div>
        <ToggleGroup
          type="single"
          value={method}
          onValueChange={(value) => value && setMethod(value as Method)}
          variant="outline"
          spacing={0}
          className="h-8"
        >
          <ToggleGroupItem value="bdtr" className="h-8 px-3">
            BDTR
          </ToggleGroupItem>
          <ToggleGroupItem value="star" className="h-8 px-3">
            STAR
          </ToggleGroupItem>
          <ToggleGroupItem value="both" className="h-8 px-3">
            Both
          </ToggleGroupItem>
        </ToggleGroup>
        <label className="flex h-8 items-center gap-2 text-sm">
          <Switch
            checked={presetOn}
            onCheckedChange={(checked) => {
              setPresetOn(checked);
              if (checked) applyPreset();
              else resetSetup();
            }}
          />
          Demo preset
        </label>
        <label className="flex h-8 items-center gap-2 text-sm">
          Seed
          <Input
            type="number"
            min={1}
            value={seed}
            className="h-8 w-16 font-mono tabular-nums"
            onChange={(event) => {
              const next = Number(event.target.value) || 1;
              setSeed(next);
              if (presetOn) applyPreset(next);
            }}
          />
        </label>
        <div className="ml-auto flex flex-wrap items-center gap-2">
          <Button onClick={() => void runSimulation()} disabled={running}>
            {running ? <Loader2 className="animate-spin" /> : null}
            {running ? "Running mission simulation…" : "Run"}
          </Button>
          <Button variant="outline" onClick={() => fileRef.current?.click()}>
            <FolderOpen />
            Load replay
          </Button>
          <Button variant="outline" onClick={resetSetup}>
            <RotateCcw />
            Reset
          </Button>
          <input
            ref={fileRef}
            type="file"
            accept="application/json,.json"
            className="hidden"
            onChange={(event) => {
              const file = event.target.files?.[0];
              event.target.value = "";
              if (file) void loadReplayFile(file);
            }}
          />
        </div>
      </header>

      <div className="flex min-h-0 flex-1">
        <motion.aside
          animate={{ width: sidebarOpen ? 280 : 56 }}
          transition={{ duration: 0.22, ease: "easeInOut" }}
          className="flex shrink-0 flex-col overflow-hidden border-r border-border bg-sidebar"
        >
          {sidebarOpen ? (
            <>
              <div className="flex items-center justify-between border-b border-border px-3 py-2">
                <h2 className="text-xs font-medium tracking-wide text-muted-foreground uppercase">Setup</h2>
                <Button variant="ghost" size="icon" onClick={() => setSidebarOpen(false)} aria-label="Collapse sidebar">
                  <Wrench />
                </Button>
              </div>
              <div className="space-y-3 p-3">
                <ToggleGroup
                  type="single"
                  value={tool}
                  onValueChange={(value) => value && setTool(value as Tool)}
                  variant="outline"
                  spacing={0}
                  disabled={presetOn || Boolean(log)}
                  className="w-full"
                >
                  <ToggleGroupItem value="drone" className="h-8 flex-1">
                    Add drone
                  </ToggleGroupItem>
                  <ToggleGroupItem value="task" className="h-8 flex-1">
                    Add task
                  </ToggleGroupItem>
                  <ToggleGroupItem value="select" className="h-8 flex-1">
                    Select
                  </ToggleGroupItem>
                </ToggleGroup>
                <p className="text-xs text-muted-foreground">
                  {presetOn
                    ? "Preset is locked. Turn it off to edit the scene."
                    : "Click the ground to add a drone or a task. Click an object to edit it."}
                </p>
                {selected && !presetOn && !log ? (
                  <Editor
                    scenario={scenario}
                    selected={selected}
                    onSave={setScenario}
                    onDelete={deleteSelected}
                  />
                ) : (
                  <p className="text-xs text-muted-foreground">Nothing selected.</p>
                )}
              </div>
              <div className="min-h-0 flex-1 border-t border-border">
                <div className="px-3 py-2 text-xs font-medium tracking-wide text-muted-foreground uppercase">
                  Payload failures
                </div>
                <div className="grid grid-cols-[72px_1fr] items-center gap-2 px-3">
                  <Label>Drone</Label>
                  <Select value={failUav} onValueChange={setFailUav} disabled={presetOn || !scenario.uavs.length}>
                    <SelectTrigger className="h-8 w-full">
                      <SelectValue />
                    </SelectTrigger>
                    <SelectContent>
                      {scenario.uavs.map((uav, index) => (
                        <SelectItem key={uav.name} value={String(index + 1)}>
                          UAV-{index + 1}
                        </SelectItem>
                      ))}
                    </SelectContent>
                  </Select>
                  <Label>Payload</Label>
                  <Select value={failCap} onValueChange={setFailCap} disabled={presetOn}>
                    <SelectTrigger className="h-8 w-full">
                      <SelectValue />
                    </SelectTrigger>
                    <SelectContent>
                      {failCaps.map((cap) => (
                        <SelectItem key={cap} value={cap}>
                          {cap}
                        </SelectItem>
                      ))}
                    </SelectContent>
                  </Select>
                  <Label>Time (s)</Label>
                  <Input
                    type="number"
                    min={0}
                    max={T_END}
                    value={failTime}
                    disabled={presetOn}
                    className="h-8 font-mono tabular-nums"
                    onChange={(event) => setFailTime(event.target.value)}
                  />
                </div>
                <div className="px-3 py-2">
                  <Button variant="outline" className="w-full" disabled={presetOn} onClick={scheduleFailure}>
                    Schedule
                  </Button>
                </div>
                <ScrollArea className="h-[calc(100%-168px)] px-3 pb-2">
                  <div className="space-y-1">
                    {scenario.payloadFailures.map((fail, index) => (
                      <div
                        key={`${fail.uavIndex}-${fail.capability}-${fail.changeTime}-${index}`}
                        className="flex h-8 items-center gap-2 rounded-md border border-border px-2 text-xs"
                      >
                        <span className="rounded-sm bg-muted px-1.5 font-mono tabular-nums">UAV-{fail.uavIndex}</span>
                        <span>{fail.capability}</span>
                        <span className="ml-auto font-mono tabular-nums">{fail.changeTime}s</span>
                        {!presetOn ? (
                          <button type="button" className="text-muted-foreground" onClick={() => deleteFailure(index)}>
                            ×
                          </button>
                        ) : null}
                      </div>
                    ))}
                  </div>
                </ScrollArea>
              </div>
              <div className="border-t border-border p-3">
                <h3 className="mb-2 text-xs font-medium tracking-wide text-muted-foreground uppercase">Legend</h3>
                <ul className="space-y-1 text-xs">
                  <li>Waiting</li>
                  <li>Assigned</li>
                  <li>In progress</li>
                  <li>Done</li>
                  <li>Deadline missed</li>
                  <li title="Static feasibility bound: may still miss its deadline under contention">Impossible</li>
                  <li>UAV</li>
                  <li>Payload lost</li>
                  <li>Reassignment</li>
                </ul>
                <p className="mt-2 text-[11px] text-muted-foreground">Tasks not marked impossible can still miss their deadlines.</p>
              </div>
            </>
          ) : (
            <div className="flex h-full flex-col items-center gap-2 py-2">
              <Button variant="ghost" size="icon" onClick={() => setSidebarOpen(true)} aria-label="Open setup">
                <Map />
              </Button>
              <Button variant="ghost" size="icon" onClick={() => setSidebarOpen(true)} aria-label="Open failures">
                <AlertTriangle />
              </Button>
              <Button variant="ghost" size="icon" onClick={() => setSidebarOpen(true)} aria-label="Open legend">
                <ListTree />
              </Button>
            </div>
          )}
        </motion.aside>

        <section className="flex min-w-[240px] flex-1 flex-col">
          <div className={`grid min-h-0 flex-1 ${both ? "grid-cols-2" : "grid-cols-1"}`}>
            <MissionCanvas
              scenario={playbackScenario}
              run={log ? log.runs.bdtr || log.runs.star || null : null}
              time={time}
              tool={tool}
              selected={selected}
              locked={presetOn || Boolean(log)}
              label={log ? (log.runs.bdtr ? "BDTR" : "STAR") : "Setup"}
              onGround={addOnGround}
              onSelect={(next) => {
                setSelected(next);
                setTool("select");
              }}
            />
            {both ? (
              <MissionCanvas
                scenario={playbackScenario}
                run={log?.runs.star || null}
                time={time}
                tool={tool}
                selected={selected}
                locked
                label="STAR"
              />
            ) : null}
          </div>
          <div className="flex h-[76px] shrink-0 items-center gap-3 border-t border-border px-3">
            <Button
              variant="outline"
              size="icon"
              disabled={!log}
              onClick={() => setPlaying((value) => !value)}
              aria-label={playing ? "Pause" : "Play"}
            >
              {playing ? <Pause /> : <Play />}
            </Button>
            <Button
              variant="outline"
              size="icon"
              disabled={!log}
              onClick={() => {
                setPlaying(false);
                setTime((value) => Math.max(0, value - 5));
              }}
              aria-label="Step back 5 seconds"
            >
              <SkipBack />
            </Button>
            <Button
              variant="outline"
              size="icon"
              disabled={!log}
              onClick={() => {
                setPlaying(false);
                setTime((value) => Math.min(tEnd, value + 5));
              }}
              aria-label="Step forward 5 seconds"
            >
              <SkipForward />
            </Button>
            <ToggleGroup
              type="single"
              value={String(speed)}
              onValueChange={(value) => value && setSpeed(Number(value))}
              variant="outline"
              spacing={0}
            >
              {SPEEDS.map((value) => (
                <ToggleGroupItem key={value} value={String(value)} className="h-8 px-2 font-mono text-xs tabular-nums">
                  {value}x
                </ToggleGroupItem>
              ))}
            </ToggleGroup>
            <div className="relative min-w-0 flex-1">
              <input
                type="range"
                min={0}
                max={tEnd}
                step={0.1}
                value={time}
                disabled={!log}
                className="h-8 w-full accent-primary"
                onChange={(event) => {
                  setPlaying(false);
                  setTime(Number(event.target.value));
                }}
              />
              <div className="pointer-events-none absolute inset-x-0 top-1/2">
                {marks.map((mark, index) => (
                  <button
                    key={`${mark.kind}-${mark.t}-${index}`}
                    type="button"
                    title={mark.title}
                    className={`pointer-events-auto absolute h-3 w-1 -translate-x-1/2 ${
                      mark.kind === "loss" ? "bg-rose-500" : "bg-amber-500"
                    }`}
                    style={{ left: `${(mark.t / tEnd) * 100}%` }}
                    onClick={() => {
                      setPlaying(false);
                      setTime(mark.t);
                    }}
                  />
                ))}
              </div>
            </div>
            <div className="w-[132px] text-right font-mono text-sm tabular-nums">
              {time.toFixed(1)} / {tEnd.toFixed(1)} s
            </div>
          </div>
        </section>

        <aside className="flex w-[260px] shrink-0 flex-col border-l border-border bg-sidebar xl:w-[300px]">
          <div className="border-b border-border p-3">
            <h2 className="mb-2 text-xs font-medium tracking-wide text-muted-foreground uppercase">Live counters</h2>
            <div className={`grid gap-2 ${both || !log ? "grid-cols-2" : "grid-cols-1"}`}>
              {(["bdtr", "star"] as RunKey[]).map((key) => {
                const run = log?.runs[key];
                if (log && !run) return null;
                const counts = run ? liveCounts(run, time, finished) : EMPTY_COUNTS;
                return (
                  <div key={key} className="rounded-md border border-border p-2">
                    <div className="mb-1 text-xs font-medium">{key === "bdtr" ? "BDTR" : "STAR"}</div>
                    <Counter label="Completed" value={counts.completed} />
                    <Counter label="Deadline missed" value={counts.missed} />
                    <Counter
                      label="Impossible"
                      value={counts.impossible}
                      title="Static feasibility bound: may still miss its deadline under contention"
                    />
                    <Counter label={finished ? "Unfinished" : "Open"} value={counts.unfinished} />
                    <Counter label="Reassignments" value={counts.reassignments} />
                    <Counter label="Mid-mission" value={counts.midMission} />
                    <Counter label="Recovery" value={counts.recoveryAssign} />
                    <Counter label="Unassigned" value={counts.unassigned} />
                  </div>
                );
              })}
            </div>
            {finished && log ? (
              <p className="mt-2 font-mono text-xs tabular-nums text-muted-foreground">
                {(["bdtr", "star"] as RunKey[])
                  .map((key) => {
                    const run = log.runs[key];
                    if (!run) return null;
                    return `${run.algorithm}: ${((run.metrics.completionRate ?? 0) * 100).toFixed(1)}%`;
                  })
                  .filter(Boolean)
                  .join(" · ")}
              </p>
            ) : null}
          </div>
          <div className="flex min-h-0 flex-1 flex-col p-3">
            <h2 className="mb-2 text-xs font-medium tracking-wide text-muted-foreground uppercase">Event feed</h2>
            {both ? (
              <div className="mb-2 flex gap-1">
                {(["bdtr", "star"] as RunKey[]).map((key) => (
                  <button
                    key={key}
                    type="button"
                    className={`h-6 rounded-md border px-1.5 text-[10px] ${
                      feedMethods.includes(key) ? "border-primary text-foreground" : "border-border text-muted-foreground"
                    }`}
                    onClick={() =>
                      setFeedMethods((current) =>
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
              {FEED_CATS.map((cat) => (
                <button
                  key={cat}
                  type="button"
                  className={`h-6 rounded-md border px-1.5 text-[10px] ${
                    feedCats.includes(cat) ? "border-primary text-foreground" : "border-border text-muted-foreground"
                  }`}
                  onClick={() =>
                    setFeedCats((current) =>
                      current.includes(cat) ? current.filter((item) => item !== cat) : [...current, cat],
                    )
                  }
                >
                  {cat.replace("_", " ")}
                </button>
              ))}
            </div>
            <ScrollArea className="min-h-0 flex-1">
              <ol className="space-y-1">
                <AnimatePresence initial={false}>
                  {feed.map((row) => (
                    <motion.li
                      key={row.key}
                      initial={{ opacity: 0 }}
                      animate={{ opacity: 1 }}
                      className="cursor-pointer rounded-md border border-border px-2 py-1 text-xs"
                      onClick={() => {
                        setPlaying(false);
                        setTime(row.ev.t);
                      }}
                    >
                      <span className="font-mono tabular-nums text-muted-foreground">{row.ev.t.toFixed(1)}s</span>{" "}
                      {both ? <span className="text-muted-foreground">{row.algorithm}</span> : null}{" "}
                      {eventUav(row.ev) ? <span className="font-mono">UAV-{eventUav(row.ev)}</span> : null}{" "}
                      {eventMessage(row.ev)}
                    </motion.li>
                  ))}
                </AnimatePresence>
              </ol>
            </ScrollArea>
            <p className="mt-2 text-xs text-muted-foreground">{status}</p>
          </div>
        </aside>
      </div>
    </div>
  );
}

function Counter({ label, value, title }: { label: string; value: number; title?: string }) {
  return (
    <div className="flex items-baseline justify-between gap-2 text-[11px]" title={title}>
      <span className="whitespace-nowrap text-muted-foreground">{label}</span>
      <span className="font-mono tabular-nums">{value}</span>
    </div>
  );
}

function Editor({
  scenario,
  selected,
  onSave,
  onDelete,
}: {
  scenario: Scenario;
  selected: NonNullable<Selection>;
  onSave: (scenario: Scenario) => void;
  onDelete: () => void;
}) {
  if (selected.kind === "drone") {
    const uav = scenario.uavs[selected.index];
    return (
      <form
        className="space-y-2"
        onSubmit={(event) => {
          event.preventDefault();
          const form = new FormData(event.currentTarget);
          const capabilities = CAPABILITIES.filter((cap) => form.get(cap) === "on");
          onSave({
            ...scenario,
            uavs: scenario.uavs.map((item, index) =>
              index === selected.index
                ? {
                    ...item,
                    name: String(form.get("name") || item.name),
                    position: [Number(form.get("x")), Number(form.get("y")), Number(form.get("z"))],
                    capabilities: capabilities.length ? capabilities : ["Camera"],
                  }
                : item,
            ),
          });
        }}
      >
        <Input name="name" defaultValue={uav.name} className="h-8" />
        <div className="grid grid-cols-3 gap-1">
          <Input name="x" type="number" step="0.1" defaultValue={uav.position[0]} className="h-8 font-mono" />
          <Input name="y" type="number" step="0.1" defaultValue={uav.position[1]} className="h-8 font-mono" />
          <Input name="z" type="number" step="0.1" defaultValue={uav.position[2]} className="h-8 font-mono" />
        </div>
        <div className="flex gap-3 text-xs">
          {CAPABILITIES.map((cap) => (
            <label key={cap} className="flex items-center gap-1">
              <input type="checkbox" name={cap} defaultChecked={uav.capabilities.includes(cap)} />
              {cap}
            </label>
          ))}
        </div>
        <div className="flex gap-2">
          <Button type="submit" className="flex-1">
            Save
          </Button>
          <Button type="button" variant="outline" onClick={onDelete}>
            Delete
          </Button>
        </div>
      </form>
    );
  }
  const task = scenario.tasks[selected.index];
  return (
    <form
      className="space-y-2"
      onSubmit={(event) => {
        event.preventDefault();
        const form = new FormData(event.currentTarget);
        onSave({
          ...scenario,
          tasks: scenario.tasks.map((item, index) =>
            index === selected.index
              ? {
                  ...item,
                  name: String(form.get("name") || item.name),
                  requiredCap: String(form.get("cap") || item.requiredCap),
                  execTime: Number(form.get("exec")),
                  priority: Number(form.get("priority")),
                  releaseTime: clamp(Number(form.get("release")), 0, T_END),
                  deadline: clamp(Number(form.get("deadline")), 0, T_END),
                }
              : item,
          ),
        });
      }}
    >
      <Input name="name" defaultValue={task.name} className="h-8" />
      <Input name="cap" defaultValue={task.requiredCap} className="h-8" />
      <div className="grid grid-cols-2 gap-1">
        <Input name="exec" type="number" defaultValue={task.execTime} className="h-8 font-mono" />
        <Input name="priority" type="number" min={1} max={3} defaultValue={task.priority} className="h-8 font-mono" />
        <Input name="release" type="number" min={0} max={T_END} defaultValue={task.releaseTime} className="h-8 font-mono" />
        <Input name="deadline" type="number" min={0} max={T_END} defaultValue={task.deadline} className="h-8 font-mono" />
      </div>
      <div className="flex gap-2">
        <Button type="submit" className="flex-1">
          Save
        </Button>
        <Button type="button" variant="outline" onClick={onDelete}>
          Delete
        </Button>
      </div>
    </form>
  );
}

export default App;
