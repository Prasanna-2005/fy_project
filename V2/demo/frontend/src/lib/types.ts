export type Capability = "Camera" | "Thermal";
export type Method = "bdtr" | "star" | "both";
export type Tool = "drone" | "task" | "select";
export type RunKey = "bdtr" | "star";

export type Uav = {
  name: string;
  position: [number, number, number];
  capabilities: string[];
  speed: number;
};

export type Task = {
  name: string;
  location: [number, number, number];
  requiredCap: string;
  execTime: number;
  priority: number;
  deadline: number;
  releaseTime: number;
};

export type PayloadFailure = {
  uavIndex: number;
  capability: string;
  changeTime: number;
};

export type Scenario = {
  world?: { size: number[] };
  tEnd: number;
  dt: number;
  initMode?: string;
  seed?: number;
  capabilities: string[];
  uavs: Uav[];
  tasks: Task[];
  payloadFailures: PayloadFailure[];
  capabilityChanges: PayloadFailure[];
  nUAV?: number;
  nTask?: number;
};

export type Frame = {
  t: number;
  ux: number[];
  uy: number[];
  uz: number[];
  us: string[];
  uq: number[][];
  uc: string[][];
  ua: number[];
  ts: string[];
  tu: number[];
  tv: string[];
};

export type MissionEvent = {
  t: number;
  type: string;
  task: number;
  uav: number;
  from: number;
  to: number;
  payload: string;
  reason: string;
  text?: string;
  realloc?: boolean;
};

export type RunMetrics = {
  nCompleted?: number;
  nDeadlineMiss?: number;
  nImpossible?: number;
  nUnfinished?: number;
  completionRate?: number;
  reallocationCount?: number;
};

export type RunLog = {
  algorithm: string;
  metrics: RunMetrics;
  impossible: boolean[];
  frames: Frame[];
  events: MissionEvent[];
  demoCounts?: Record<string, number>;
  finalTasks?: unknown[];
};

export type MissionLog = {
  version?: number;
  method: string;
  scenario: Scenario;
  runs: {
    bdtr?: RunLog;
    star?: RunLog;
  };
};

export type Selection = { kind: "drone" | "task"; index: number } | null;

export type LiveCounts = {
  completed: number;
  missed: number;
  impossible: number;
  unfinished: number;
  reassignments: number;
  midMission: number;
  recoveryAssign: number;
  unassigned: number;
};
