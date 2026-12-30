import { cn } from "@/lib/utils";
import type { GcRoom } from "@/lib/groupchat-api";

export const AGENT_USER_ID = 0;

export function Avatar({ name, color, size = "md", daisy = false }: {
  name: string;
  color?: string;
  size?: "sm" | "md" | "lg";
  daisy?: boolean;
}) {
  const dims = size === "sm" ? "h-7 w-7 text-ui-micro" : size === "lg" ? "h-11 w-11 text-ui-body" : "h-9 w-9 text-ui-label";
  if (daisy) {
    return (
      <span className={cn("grid shrink-0 place-items-center overflow-hidden rounded-full border border-border/60 bg-[var(--style-message,hsl(var(--secondary)))]", dims)}>
        <img src="/brand/daisy_mark.svg" alt="daisy" className="h-[78%] w-[78%]" draggable={false} />
      </span>
    );
  }
  return (
    <span
      aria-hidden
      className={cn("grid shrink-0 select-none place-items-center rounded-full font-semibold text-white", dims)}
      style={{ backgroundColor: color || "var(--style-accent, #1A5FAF)" }}
    >
      {(name.trim()[0] || "?").toUpperCase()}
    </span>
  );
}

export function roomAvatar(room: GcRoom, meId: number) {
  if (room.kind === "private_agent") return <Avatar name="daisy" daisy />;
  if (room.kind === "private_dm") {
    const other = room.members.find(m => m.id !== meId);
    return <Avatar name={other?.display_name || room.title} color={other?.color} />;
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
