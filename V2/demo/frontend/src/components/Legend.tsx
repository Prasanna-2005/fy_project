import type { ReactNode } from "react";

import {
  MidwayIcon,
  PayloadLostIcon,
  ReassignIcon,
  TaskAssignedIcon,
  TaskDoneIcon,
  TaskImpossibleIcon,
  TaskMissedIcon,
  TaskProgressIcon,
  TaskWaitingIcon,
  UavDegradedIcon,
  UavFailedIcon,
  UavHealthyIcon,
} from "@/components/StateIcons";

function Row({ icon, label, title }: { icon: ReactNode; label: string; title?: string }) {
  return (
    <li className="flex items-center gap-1.5 text-[11px]" title={title}>
      <span className="inline-flex size-4 items-center justify-center">{icon}</span>
      {label}
    </li>
  );
}

export function Legend() {
  return (
    <div className="grid grid-cols-[1.15fr_1fr] gap-x-2 gap-y-1.5">
      <div>
        <h4 className="mb-1 text-[11px] font-medium tracking-wide text-muted-foreground uppercase">Tasks</h4>
        <ul className="space-y-0.5">
          <Row icon={<TaskWaitingIcon className="size-4" />} label="Waiting" />
          <Row icon={<TaskAssignedIcon className="size-4" />} label="Assigned" />
          <Row icon={<TaskProgressIcon className="size-4" />} label="In progress" />
          <Row icon={<TaskDoneIcon className="size-4" />} label="Done" />
          <Row icon={<TaskMissedIcon className="size-4" />} label="Deadline missed" />
          <Row
            icon={<TaskImpossibleIcon className="size-4" />}
            label="Impossible"
            title="Static feasibility bound: may still miss its deadline under contention"
          />
        </ul>
      </div>
      <div>
        <h4 className="mb-1 text-[11px] font-medium tracking-wide text-muted-foreground uppercase">UAVs</h4>
        <ul className="space-y-0.5">
          <Row icon={<UavHealthyIcon className="size-4" />} label="Healthy" />
          <Row icon={<UavDegradedIcon className="size-4" />} label="Degraded" />
          <Row icon={<UavFailedIcon className="size-4" />} label="Failed" />
        </ul>
      </div>
      <div>
        <h4 className="mb-1 text-[11px] font-medium tracking-wide text-muted-foreground uppercase">Events</h4>
        <ul className="space-y-0.5">
          <Row icon={<PayloadLostIcon className="size-4" />} label="Payload lost" />
          <Row icon={<ReassignIcon className="size-4" />} label="Reassignment" />
          <Row icon={<MidwayIcon className="size-4" />} label="Mid-mission release" />
        </ul>
      </div>
      <p className="col-span-2 text-[11px] leading-snug text-muted-foreground">Tasks not marked impossible can still miss their deadlines.</p>
    </div>
  );
}
