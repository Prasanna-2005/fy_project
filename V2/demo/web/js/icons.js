/** Shared SVG icons for map markers, legend, and the event feed. */

const SVG_ATTR = 'viewBox="0 0 24 24" width="24" height="24" aria-hidden="true" focusable="false"';

export function quadcopterSvg() {
  return `<svg ${SVG_ATTR} class="icon-quad">
    <circle cx="5.5" cy="5.5" r="3.1" fill="none" stroke="currentColor" stroke-width="1.6"/>
    <circle cx="18.5" cy="5.5" r="3.1" fill="none" stroke="currentColor" stroke-width="1.6"/>
    <circle cx="5.5" cy="18.5" r="3.1" fill="none" stroke="currentColor" stroke-width="1.6"/>
    <circle cx="18.5" cy="18.5" r="3.1" fill="none" stroke="currentColor" stroke-width="1.6"/>
    <path d="M8 8 L16 16 M16 8 L8 16" fill="none" stroke="currentColor" stroke-width="1.6"/>
    <rect x="9.2" y="9.2" width="5.6" height="5.6" rx="0.8" fill="currentColor"/>
  </svg>`;
}

export function diamondSvg() {
  return `<svg ${SVG_ATTR} class="icon-diamond">
    <path d="M12 2.8 L21.2 12 L12 21.2 L2.8 12 Z" fill="currentColor"/>
  </svg>`;
}

export function pendingSvg() {
  return `<svg ${SVG_ATTR} class="icon-pending">
    <path d="M12 3.2 L20.8 12 L12 20.8 L3.2 12 Z" fill="none" stroke="currentColor" stroke-width="1.6" stroke-dasharray="2.4 2"/>
  </svg>`;
}

export function checkSvg() {
  return `<svg ${SVG_ATTR} class="icon-check">
    <path d="M5 12.5 L10 17.5 L19 7.5" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"/>
  </svg>`;
}

export function crossSvg() {
  return `<svg ${SVG_ATTR} class="icon-cross">
    <path d="M6 6 L18 18 M18 6 L6 18" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"/>
  </svg>`;
}

export function impossibleSvg() {
  return `<svg ${SVG_ATTR} class="icon-impossible">
    <rect x="3.5" y="3.5" width="17" height="17" rx="1.5" fill="currentColor" opacity="0.35"/>
    <path d="M5 19 L19 5" fill="none" stroke="currentColor" stroke-width="2"/>
  </svg>`;
}

export function taskIconSvg(state) {
  if (state === "pending") return pendingSvg();
  if (state === "done") return checkSvg();
  if (state === "missed") return crossSvg();
  if (state === "impossible") return impossibleSvg();
  return diamondSvg();
}

export function payloadSvg() {
  return `<svg ${SVG_ATTR} class="icon-payload">
    <rect x="5" y="7" width="14" height="11" rx="1.5" fill="none" stroke="currentColor" stroke-width="1.7"/>
    <path d="M9 7 V5.5 h6 V7" fill="none" stroke="currentColor" stroke-width="1.7"/>
  </svg>`;
}

export function reassignSvg() {
  return `<svg ${SVG_ATTR} class="icon-reassign">
    <path d="M4 12 H16 M13 8 L17 12 L13 16" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/>
  </svg>`;
}

export function releaseSvg() {
  return `<svg ${SVG_ATTR} class="icon-release">
    <circle cx="12" cy="12" r="7.2" fill="none" stroke="currentColor" stroke-width="1.7"/>
    <path d="M12 8.2 V12.2 L15 14" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round"/>
  </svg>`;
}

export function eventIconSvg(kind) {
  if (kind === "drone") return quadcopterSvg();
  if (kind === "payload_lost") return payloadSvg();
  if (kind === "completed") return checkSvg();
  if (kind === "reassigned") return reassignSvg();
  if (kind === "released") return releaseSvg();
  if (kind === "deadline_missed") return crossSvg();
  if (kind === "impossible") return impossibleSvg();
  return diamondSvg();
}
