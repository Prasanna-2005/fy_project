export const palette = {
  waiting: "#64748b",
  assigned: "#3b82f6",
  progress: "#3b82f6",
  done: "#22c55e",
  missed: "#e11d48",
  impossible: "#6b7280",
  reassign: "#d4a017",
  midway: "#22d3ee",
  uavBody: "#e8eef4",
  uavHealthy: "#3b82f6",
  uavDegraded: "#d4a017",
  uavFailed: "#e11d48",
  loss: "#e11d48",
} as const;

export type TaskVisualState =
  | "waiting"
  | "assigned"
  | "in_progress"
  | "done"
  | "missed"
  | "impossible";

export type UavVisualState = "healthy" | "degraded" | "failed";
