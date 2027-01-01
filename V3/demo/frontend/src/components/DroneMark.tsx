export function DroneMark({ className }: { className?: string }) {
  return (
    <svg viewBox="0 0 32 32" className={className} aria-hidden="true">
      <circle cx="16" cy="16" r="3" fill="currentColor" />
      <path d="M8 10h5M19 10h5M8 22h5M19 22h5" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" />
      <circle cx="8" cy="10" r="2.2" fill="none" stroke="#3b82f6" strokeWidth="1.4" />
      <circle cx="24" cy="10" r="2.2" fill="none" stroke="#3b82f6" strokeWidth="1.4" />
      <circle cx="8" cy="22" r="2.2" fill="none" stroke="#3b82f6" strokeWidth="1.4" />
      <circle cx="24" cy="22" r="2.2" fill="none" stroke="#3b82f6" strokeWidth="1.4" />
    </svg>
  );
}
