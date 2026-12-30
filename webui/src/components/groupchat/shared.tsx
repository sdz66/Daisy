import { useEffect, useState } from "react";
import { cn } from "@/lib/utils";
import { groupchatApi, type GcRoom } from "@/lib/groupchat-api";

export const AGENT_USER_ID = 0;

// Avatar blobs are fetched with auth and cached as object URLs per
// user+version, so message lists do not refetch the same image.
const avatarCache = new Map<string, Promise<string | null>>();

function avatarUrl(userId: number, version: number): Promise<string | null> {
  const key = `${userId}:${version}`;
  let cached = avatarCache.get(key);
  if (!cached) {
    cached = groupchatApi.avatarBlob(userId)
      .then(blob => URL.createObjectURL(blob))
      .catch(() => null);
    avatarCache.set(key, cached);
  }
  return cached;
}

export function Avatar({ name, color, size = "md", daisy = false, userId, hasAvatar, avatarVersion = 0 }: {
  name: string;
  color?: string;
  size?: "sm" | "md" | "lg" | "xl";
  daisy?: boolean;
  userId?: number;
  hasAvatar?: boolean;
  avatarVersion?: number;
}) {
  const dims = size === "sm" ? "h-7 w-7 text-ui-micro"
    : size === "lg" ? "h-11 w-11 text-ui-body"
      : size === "xl" ? "h-20 w-20 text-title"
        : "h-9 w-9 text-ui-label";
  const [src, setSrc] = useState<string | null>(null);
  useEffect(() => {
    if (!hasAvatar || !userId) {
      setSrc(null);
      return;
    }
    let cancelled = false;
    void avatarUrl(userId, avatarVersion).then(url => {
      if (!cancelled) setSrc(url);
    });
    return () => { cancelled = true; };
  }, [hasAvatar, userId, avatarVersion]);

  if (daisy) {
    return (
      <span className={cn("grid shrink-0 place-items-center overflow-hidden rounded-full border border-border/60 bg-[var(--style-message,hsl(var(--secondary)))]", dims)}>
        <img src="/brand/daisy_mark.svg" alt="daisy" className="h-[78%] w-[78%]" draggable={false} />
      </span>
    );
  }
  if (src) {
    return (
      <span className={cn("block shrink-0 overflow-hidden rounded-full", dims)}>
        <img src={src} alt={name} className="h-full w-full object-cover" draggable={false} />
      </span>
    );
  }
  return (
    <span
      aria-hidden
      title={name}
      className={cn("grid shrink-0 select-none place-items-center overflow-hidden rounded-full text-white", dims)}
      style={{ backgroundColor: color || "var(--style-accent, #1A5FAF)" }}
    >
      <svg viewBox="0 0 24 24" className="h-[72%] w-[72%]" aria-hidden>
        <circle cx="12" cy="9" r="4.2" fill="currentColor" />
        <path d="M3.5 21c1.2-3.8 4.4-5.7 8.5-5.7s7.3 1.9 8.5 5.7Z" fill="currentColor" opacity="0.85" />
      </svg>
    </span>
  );
}

export function roomAvatar(room: GcRoom, meId: number) {
  if (room.kind === "private_agent") return <Avatar name="daisy" daisy />;
  if (room.kind === "private_dm") {
    const other = room.members.find(m => m.id !== meId);
    return (
      <Avatar
        name={other?.display_name || room.title}
        color={other?.color}
        userId={other?.id}
        hasAvatar={other?.has_avatar}
        avatarVersion={other?.avatar_updated_at}
      />
    );
  }
  return <Avatar name={room.title} />;
}

export function formatClock(epochSeconds: number): string {
  const date = new Date(epochSeconds * 1000);
  return date.toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" });
}

export function formatListTime(epochSeconds: number | null, _todayLabel: string, yesterdayLabel: string): string {
  if (!epochSeconds) return "";
  const date = new Date(epochSeconds * 1000);
  const now = new Date();
  const startOf = (d: Date) => new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
  const days = Math.round((startOf(now) - startOf(date)) / 86_400_000);
  if (days === 0) return formatClock(epochSeconds);
  if (days === 1) return yesterdayLabel;
  if (days < 7) return date.toLocaleDateString([], { weekday: "short" });
  return date.toLocaleDateString([], { month: "numeric", day: "numeric" });
}

export function formatDivider(epochSeconds: number, todayLabel: string, yesterdayLabel: string): string {
  const date = new Date(epochSeconds * 1000);
  const now = new Date();
  const startOf = (d: Date) => new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
  const days = Math.round((startOf(now) - startOf(date)) / 86_400_000);
  const clock = formatClock(epochSeconds);
  if (days === 0) return `${todayLabel} ${clock}`;
  if (days === 1) return `${yesterdayLabel} ${clock}`;
  return `${date.toLocaleDateString([], { month: "numeric", day: "numeric" })} ${clock}`;
}

export function formatBytes(size: number): string {
  if (size < 1024) return `${size} B`;
  if (size < 1024 * 1024) return `${(size / 1024).toFixed(1)} KB`;
  return `${(size / 1024 / 1024).toFixed(1)} MB`;
}
