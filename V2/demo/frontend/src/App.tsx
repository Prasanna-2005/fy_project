import { useEffect, useRef, useState } from "react";
import { FolderOpen } from "lucide-react";

import { Button } from "@/components/ui/button";
import { StackPreview } from "@/scene/StackPreview";

type StatusPayload = {
  backend?: string;
};

type ReplaySummary = {
  method: string;
  tEnd: number;
  nUAV: number;
  nTask: number;
};

function statusLabel(backend: string | undefined, offline: boolean): string {
  if (offline) {
    return "Mission server unavailable. Open the demo using its start script.";
  }
  if (backend === "matlab-engine") {
    return "Ready";
  }
  return "Ready (slow mode)";
}

export function App() {
  const fileRef = useRef<HTMLInputElement>(null);
  const [status, setStatus] = useState("Checking mission server…");
  const [replay, setReplay] = useState<ReplaySummary | null>(null);
  const [replayError, setReplayError] = useState<string | null>(null);

  useEffect(() => {
    fetch("/api/status")
      .then((response) => response.json() as Promise<StatusPayload>)
      .then((payload) => setStatus(statusLabel(payload.backend, false)))
      .catch(() => setStatus(statusLabel(undefined, true)));
  }, []);

  async function loadReplayFile(file: File) {
    setReplayError(null);
    try {
      const data = JSON.parse(await file.text()) as {
        method?: string;
        scenario?: { tEnd?: number; nUAV?: number; nTask?: number };
        runs?: unknown;
      };
      if (!data.runs || !data.scenario) {
        throw new Error("Saved replay is missing scenario or runs.");
      }
      setReplay({
        method: String(data.method ?? "unknown"),
        tEnd: Number(data.scenario.tEnd ?? 0),
        nUAV: Number(data.scenario.nUAV ?? 0),
        nTask: Number(data.scenario.nTask ?? 0),
      });
    } catch (error) {
      setReplay(null);
      setReplayError(error instanceof Error ? error.message : String(error));
    }
  }

  async function loadBundledSample() {
    setReplayError(null);
    try {
      const response = await fetch("/samples/seed7-both.json");
      if (!response.ok) {
        throw new Error("Saved sample is not available.");
      }
      const blob = await response.blob();
      await loadReplayFile(new File([blob], "seed7-both.json", { type: "application/json" }));
    } catch (error) {
      setReplayError(error instanceof Error ? error.message : String(error));
    }
  }

  return (
    <div className="flex h-full flex-col bg-background text-foreground">
      <header className="flex h-12 items-center justify-between border-b border-border px-4">
        <div>
          <h1 className="text-sm font-semibold tracking-tight">Multi-UAV Task Recovery</h1>
          <p className="text-xs text-muted-foreground">BDTR baseline vs STAR reallocation · Mission replay</p>
        </div>
        <div className="flex items-center gap-2">
          <Button variant="outline" onClick={() => fileRef.current?.click()}>
            <FolderOpen />
            Load replay
          </Button>
          <Button variant="outline" onClick={() => void loadBundledSample()}>
            Load sample
          </Button>
          <input
            ref={fileRef}
            type="file"
            accept="application/json,.json"
            className="hidden"
            onChange={(event) => {
              const file = event.target.files?.[0];
              event.target.value = "";
              if (file) {
                void loadReplayFile(file);
              }
            }}
          />
        </div>
      </header>

      <main className="grid min-h-0 flex-1 grid-cols-[280px_1fr]">
        <aside className="flex flex-col gap-4 border-r border-border bg-sidebar p-4">
          <section className="space-y-2">
            <h2 className="text-xs font-medium tracking-wide text-muted-foreground uppercase">Status</h2>
            <p className="text-sm">{status}</p>
          </section>
          <section className="space-y-2">
            <h2 className="text-xs font-medium tracking-wide text-muted-foreground uppercase">Saved replay</h2>
            {replay ? (
              <dl className="grid grid-cols-[auto_1fr] gap-x-3 gap-y-1 font-mono text-xs tabular-nums">
                <dt className="text-muted-foreground">Method</dt>
                <dd>{replay.method}</dd>
                <dt className="text-muted-foreground">Horizon</dt>
                <dd>{replay.tEnd.toFixed(1)} s</dd>
                <dt className="text-muted-foreground">Fleet</dt>
                <dd>
                  {replay.nUAV} UAV / {replay.nTask} tasks
                </dd>
              </dl>
            ) : (
              <p className="text-sm text-muted-foreground">Load a log JSON from disk. No simulation run is required.</p>
            )}
            {replayError ? <p className="text-sm text-destructive">{replayError}</p> : null}
          </section>
          <section className="mt-auto space-y-1 text-xs text-muted-foreground">
            <p>
              Clock <span className="font-mono text-foreground tabular-nums">0.0 / 250.0 s</span>
            </p>
            <p>Design tokens: dark slate, blue accent, 6 px radii, 32 px controls.</p>
          </section>
        </aside>
        <section className="min-h-0">
          <StackPreview />
        </section>
      </main>
    </div>
  );
}

export default App;
