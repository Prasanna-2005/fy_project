import { palette } from "@/lib/palette";

type IconProps = { className?: string };

export function TaskWaitingIcon({ className }: IconProps) {
  return (
    <svg viewBox="0 0 16 16" className={className} aria-hidden="true">
      <rect x="3" y="3" width="10" height="10" fill="none" stroke={palette.waiting} strokeDasharray="2 2" />
    </svg>
  );
}

export function TaskAssignedIcon({ className }: IconProps) {
  return (
    <svg viewBox="0 0 16 16" className={className} aria-hidden="true">
      <path d="M8 2.2 13.8 8 8 13.8 2.2 8Z" fill="none" stroke={palette.assigned} strokeWidth="1.4" />
    </svg>
  );
}

export function TaskProgressIcon({ className }: IconProps) {
  return (
    <svg viewBox="0 0 16 16" className={className} aria-hidden="true">
      <path d="M8 2.2 13.8 8 8 13.8 2.2 8Z" fill={palette.progress} />
      <circle cx="8" cy="8" r="6.2" fill="none" stroke={palette.progress} strokeWidth="1.2" strokeDasharray="18 20" />
    </svg>
  );
}

export function TaskDoneIcon({ className }: IconProps) {
  return (
    <svg viewBox="0 0 16 16" className={className} aria-hidden="true">
      <path d="M3.5 8.2 6.6 11.2 12.6 4.6" fill="none" stroke={palette.done} strokeWidth="1.6" />
    </svg>
  );
}

export function TaskMissedIcon({ className }: IconProps) {
  return (
    <svg viewBox="0 0 16 16" className={className} aria-hidden="true">
      <path d="M4 4 12 12M12 4 4 12" stroke={palette.missed} strokeWidth="1.6" />
    </svg>
  );
}

export function TaskImpossibleIcon({ className }: IconProps) {
  return (
    <svg viewBox="0 0 16 16" className={className} aria-hidden="true">
      <rect x="2.5" y="2.5" width="11" height="11" fill="#374151" stroke={palette.impossible} />
      <path d="M3 13 13 3" stroke="#d1d5db" strokeWidth="1.3" />
    </svg>
  );
}

export function UavHealthyIcon({ className }: IconProps) {
  return (
    <svg viewBox="0 0 16 16" className={className} aria-hidden="true">
      <rect x="5" y="6.5" width="6" height="3" rx="0.6" fill={palette.uavBody} />
      <circle cx="8" cy="8" r="1.2" fill={palette.uavHealthy} />
    </svg>
  );
}

export function UavDegradedIcon({ className }: IconProps) {
  return (
    <svg viewBox="0 0 16 16" className={className} aria-hidden="true">
      <rect x="5" y="6.5" width="6" height="3" rx="0.6" fill={palette.uavBody} />
      <circle cx="8" cy="8" r="1.2" fill={palette.uavDegraded} />
    </svg>
  );
}

export function UavFailedIcon({ className }: IconProps) {
  return (
    <svg viewBox="0 0 16 16" className={className} aria-hidden="true">
      <rect x="5" y="6.5" width="6" height="3" rx="0.6" fill="#7f1d1d" />
      <circle cx="8" cy="8" r="1.2" fill={palette.uavFailed} />
    </svg>
  );
}

export function PayloadLostIcon({ className }: IconProps) {
  return (
    <svg viewBox="0 0 16 16" className={className} aria-hidden="true">
      <circle cx="8" cy="8" r="5.2" fill="none" stroke={palette.loss} strokeWidth="1.4" />
    </svg>
  );
}

export function ReassignIcon({ className }: IconProps) {
  return (
    <svg viewBox="0 0 16 16" className={className} aria-hidden="true">
      <path d="M3 8h8M9 5.5 12.5 8 9 10.5" fill="none" stroke={palette.reassign} strokeWidth="1.4" />
    </svg>
  );
}

export function MidwayIcon({ className }: IconProps) {
  return (
    <svg viewBox="0 0 16 16" className={className} aria-hidden="true">
      <circle cx="8" cy="8" r="5.2" fill="none" stroke={palette.midway} strokeWidth="1.4" />
    </svg>
  );
}
