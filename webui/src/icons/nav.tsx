/**
 * Bottom-navigation icons, drawn for daisy: filled duotone shapes on a
 * 24 grid so they stay legible at tab-bar size in light and dark.
 * Petal blue / yellow core echo the brand mark; the rest inherit
 * currentColor with a soft secondary tone.
 */

interface NavIconProps {
  className?: string;
}

/** Private chat with daisy: the flower itself. */
export function NavPrivateIcon({ className }: NavIconProps) {
  const petals = [0, 45, 90, 135, 180, 225, 270, 315];
  return (
    <svg viewBox="0 0 24 24" className={className} aria-hidden>
      {petals.map(deg => (
        <ellipse
          key={deg}
          cx="12"
          cy="6.4"
          rx="2.7"
          ry="4.1"
          fill="currentColor"
          opacity={deg % 90 === 0 ? 1 : 0.72}
          transform={`rotate(${deg} 12 12)`}
        />
      ))}
      <circle cx="12" cy="12" r="3.1" fill="#F5C22F" stroke="#fff" strokeWidth="1.1" />
    </svg>
  );
}

/** Group chat: two overlapping speech bubbles. */
export function NavGroupsIcon({ className }: NavIconProps) {
  return (
    <svg viewBox="0 0 24 24" className={className} aria-hidden>
      <path
        d="M14.5 3.5h4.1c1.9 0 3.4 1.5 3.4 3.4v5.2c0 1.9-1.5 3.4-3.4 3.4h-1.2v3.2l-3.9-3.2h-.4c-1.4 0-2.6-.8-3.1-2V6.9c0-1.9 2-3.4 4.5-3.4Z"
        fill="currentColor"
        opacity="0.45"
      />
      <path
        d="M5.4 7.5h7.2c1.9 0 3.4 1.5 3.4 3.4v5.2c0 1.9-1.5 3.4-3.4 3.4H8.1L4 22v-4.1C2.8 17.2 2 15.8 2 14.1v-3.2c0-1.9 1.5-3.4 3.4-3.4Z"
        fill="currentColor"
      />
      <circle cx="6.2" cy="13.5" r="1.35" fill="#fff" />
      <circle cx="10" cy="13.5" r="1.35" fill="#fff" />
      <circle cx="13.8" cy="13.5" r="1.35" fill="#fff" opacity="0.85" />
    </svg>
  );
}

/** Tools & skills: a bold wrench with a spark. */
export function NavToolsIcon({ className }: NavIconProps) {
  return (
    <svg viewBox="0 0 24 24" className={className} aria-hidden>
      <path
        d="M15.4 2.8a5.6 5.6 0 0 0-5.5 6.9L3.2 16.4a3.1 3.1 0 1 0 4.4 4.4l6.7-6.7a5.6 5.6 0 0 0 6.9-5.5l-3.9 3.9-3.4-1.2-1.2-3.4 3.9-3.9a5.7 5.7 0 0 0-1.2-.2Z"
        fill="currentColor"
      />
      <path
        d="M19.6 14.2l.9 2.3 2.3.9-2.3.9-.9 2.3-.9-2.3-2.3-.9 2.3-.9.9-2.3Z"
        fill="#F5C22F"
      />
    </svg>
  );
}

/** Settings: a filled gear with a clear hub. */
export function NavSettingsIcon({ className }: NavIconProps) {
  const teeth = [0, 45, 90, 135, 180, 225, 270, 315];
  return (
    <svg viewBox="0 0 24 24" className={className} aria-hidden>
      {teeth.map(deg => (
        <rect
          key={deg}
          x="10.7"
          y="1.8"
          width="2.6"
          height="5"
          rx="1.3"
          fill="currentColor"
          transform={`rotate(${deg} 12 12)`}
        />
      ))}
      <circle cx="12" cy="12" r="6.4" fill="currentColor" />
      <circle cx="12" cy="12" r="2.9" fill="#fff" />
      <circle cx="12" cy="12" r="1.5" fill="currentColor" opacity="0.55" />
    </svg>
  );
}
