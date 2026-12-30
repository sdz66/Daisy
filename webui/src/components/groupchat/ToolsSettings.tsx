import { useEffect, useRef, useState } from "react";
import { useTranslation } from "react-i18next";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { LogOut } from "@/icons";
import {
  groupchatApi, GroupchatError,
  type GcCapabilities, type GcCapability, type GcUser,
} from "@/lib/groupchat-api";
import { cn } from "@/lib/utils";
import { Avatar } from "./shared";

function Toggle({ enabled, busy, onChange, label }: {
  enabled: boolean;
  busy: boolean;
  onChange: (next: boolean) => void;
  label: string;
}) {
  return (
    <button
      type="button"
      role="switch"
      aria-checked={enabled}
      aria-label={label}
      disabled={busy}
      onClick={() => onChange(!enabled)}
      className={cn(
        "relative h-6 w-11 shrink-0 rounded-full transition-colors disabled:opacity-50",
        enabled ? "bg-[var(--style-accent,#1A5FAF)]" : "bg-foreground/20",
      )}
    >
      <span className={cn(
        "absolute top-0.5 h-5 w-5 rounded-full bg-white shadow transition-all",
        enabled ? "start-[1.375rem]" : "start-0.5",
      )} />
    </button>
  );
}

function CapabilityRow({ item, busy, onToggle }: {
  item: GcCapability;
  busy: boolean;
  onToggle: (next: boolean) => void;
}) {
  return (
    <div className="flex items-center gap-3 rounded-panel border border-border/60 bg-card px-3.5 py-3">
      <div className="min-w-0 flex-1">
        <p className="truncate text-ui-body font-medium">{item.name}</p>
        {item.description && (
          <p className="mt-0.5 text-ui-label text-muted-foreground">{item.description}</p>
        )}
      </div>
      <Toggle enabled={item.enabled} busy={busy} onChange={onToggle} label={item.name} />
    </div>
  );
}

export function ToolsPage() {
  const { t } = useTranslation();
  const [caps, setCaps] = useState<GcCapabilities | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busyId, setBusyId] = useState<string | null>(null);

  useEffect(() => {
    let cancelled = false;
    groupchatApi.capabilities()
      .then(data => { if (!cancelled) setCaps(data); })
      .catch(() => { if (!cancelled) setError(t("groupchat.loadFailed")); });
    return () => { cancelled = true; };
  }, [t]);

  const toggle = async (kind: "tool" | "skill", item: GcCapability, next: boolean) => {
    setBusyId(`${kind}:${item.id}`);
    setError(null);
    try {
      setCaps(await groupchatApi.setCapability(kind, item.id, next));
    } catch (err) {
      setError(err instanceof GroupchatError && err.message !== "network" ? err.message : t("groupchat.loadFailed"));
    } finally {
      setBusyId(null);
    }
  };

  return (
    <div className="min-h-0 flex-1 overflow-y-auto overscroll-contain px-4 py-5">
      <div className="mx-auto flex max-w-2xl flex-col gap-5">
        <div>
          <h2 className="text-title">{t("groupchat.navTools")}</h2>
          {caps?.model && (
            <p className="mt-1 text-ui-label text-muted-foreground">
              {t("groupchat.currentModel")}：{caps.model}
            </p>
          )}
        </div>
        {error && <p role="alert" className="text-ui-label text-destructive">{error}</p>}
        {!caps && !error && <p className="text-ui-label text-muted-foreground">…</p>}
        {caps && (
          <>
            <section className="flex flex-col gap-2">
              <h3 className="text-ui-heading">{t("groupchat.toolsSection")}</h3>
              {caps.tools.map(item => (
                <CapabilityRow key={item.id} item={item} busy={busyId === `tool:${item.id}`}
                  onToggle={next => void toggle("tool", item, next)} />
              ))}
            </section>
            <section className="flex flex-col gap-2">
              <h3 className="text-ui-heading">{t("groupchat.skillsSection")}</h3>
              {caps.skills.map(item => (
                <CapabilityRow key={item.id} item={item} busy={busyId === `skill:${item.id}`}
                  onToggle={next => void toggle("skill", item, next)} />
              ))}
            </section>
            <p className="text-ui-micro text-muted-foreground">{caps.note}</p>
          </>
        )}
      </div>
    </div>
  );
}

export function SettingsPage({ me, onProfileChanged, onLogout }: {
  me: GcUser;
  onProfileChanged: (user: GcUser) => void;
  onLogout: () => void;
}) {
  const { t } = useTranslation();
  const [name, setName] = useState(me.display_name);
  const [busy, setBusy] = useState(false);
  const [notice, setNotice] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [confirmLogout, setConfirmLogout] = useState(false);
  const fileRef = useRef<HTMLInputElement>(null);

  useEffect(() => setName(me.display_name), [me.display_name]);

  const run = async (action: () => Promise<GcUser>) => {
    setBusy(true);
    setError(null);
    setNotice(null);
    try {
      onProfileChanged(await action());
      setNotice(t("groupchat.saved"));
    } catch (err) {
      setError(err instanceof GroupchatError && err.message !== "network" ? err.message : t("groupchat.loadFailed"));
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="min-h-0 flex-1 overflow-y-auto overscroll-contain px-4 py-5">
      <div className="mx-auto flex max-w-2xl flex-col gap-5">
        <h2 className="text-title">{t("groupchat.navSettings")}</h2>

        <section className="flex flex-col items-center gap-3 rounded-panel border border-border/60 bg-card px-4 py-6">
          <Avatar
            name={me.display_name}
            color={me.color}
            size="xl"
            userId={me.id}
            hasAvatar={me.has_avatar}
            avatarVersion={me.avatar_updated_at}
          />
          <div className="text-center">
            <p className="text-ui-heading">{me.display_name}</p>
            <p className="text-ui-label text-muted-foreground">@{me.username}</p>
          </div>
          <input
            ref={fileRef}
            type="file"
            accept="image/*"
            className="hidden"
            onChange={e => {
              const file = e.target.files?.[0];
              e.target.value = "";
              if (file) void run(() => groupchatApi.uploadAvatar(file));
            }}
          />
          <Button type="button" size="sm" variant="outline" disabled={busy}
            onClick={() => fileRef.current?.click()}>
            {t("groupchat.changeAvatar")}
          </Button>
        </section>

        <section className="flex flex-col gap-3 rounded-panel border border-border/60 bg-card px-4 py-4">
          <label className="flex flex-col gap-1.5 text-ui-label">
            {t("groupchat.displayName")}
            <span className="flex gap-2">
              <Input value={name} onChange={e => setName(e.target.value)} maxLength={40} />
              <Button type="button" size="sm" className="shrink-0 self-center"
                disabled={busy || !name.trim() || name.trim() === me.display_name}
                onClick={() => void run(() => groupchatApi.updateProfile(name.trim()))}>
                {t("groupchat.confirm")}
              </Button>
            </span>
          </label>
          <p className="text-ui-micro text-muted-foreground">{t("groupchat.profileHint")}</p>
          {notice && <p role="status" className="text-ui-label text-emerald-600">{notice}</p>}
          {error && <p role="alert" className="text-ui-label text-destructive">{error}</p>}
        </section>

        <section className="rounded-panel border border-border/60 bg-card px-4 py-4">
          {confirmLogout ? (
            <div className="flex items-center gap-2">
              <p className="flex-1 text-ui-label">{t("groupchat.logoutConfirm")}</p>
              <Button type="button" size="sm" variant="ghost" onClick={() => setConfirmLogout(false)}>
                {t("groupchat.cancel")}
              </Button>
              <Button type="button" size="sm" variant="destructive" onClick={onLogout}>
                {t("groupchat.logout")}
              </Button>
            </div>
          ) : (
            <Button type="button" variant="ghost" className="justify-start text-destructive"
              onClick={() => setConfirmLogout(true)}>
              <LogOut className="me-2 h-4 w-4" />{t("groupchat.logout")}
            </Button>
          )}
        </section>
      </div>
    </div>
  );
}
