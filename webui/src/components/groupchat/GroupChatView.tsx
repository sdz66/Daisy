import { useCallback, useEffect, useRef, useState } from "react";
import { useTranslation } from "react-i18next";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogTitle } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { MessageSquare, Plus, SearchIcon, SettingsIcon, Sparkle, Wrench } from "@/icons";
import {
  groupchatApi, subscribeGroupchatEvents, GroupchatError,
  type GcRoom, type GcUser,
} from "@/lib/groupchat-api";
import { cn } from "@/lib/utils";
import { GroupChatRoom } from "./GroupChatRoom";
import { SettingsPage, ToolsPage } from "./ToolsSettings";
import { Avatar, formatListTime, roomAvatar } from "./shared";
import "./groupchat.css";

type DialogKind = "create" | "join" | "dm" | null;
type TabKind = "private" | "groups" | "tools" | "settings";

export function GroupChatView({ roomId, onOpenRoom }: {
  roomId: number | null;
  onOpenRoom: (roomId: number | null) => void;
}) {
  const { t } = useTranslation();
  const [me, setMe] = useState<GcUser | null | undefined>(undefined);
  const [rooms, setRooms] = useState<GcRoom[]>([]);
  const [roomsError, setRoomsError] = useState<string | null>(null);
  const [dialog, setDialog] = useState<DialogKind>(null);
  const [tab, setTab] = useState<TabKind>("private");
  const [filter, setFilter] = useState("");
  const refreshTimer = useRef<number | null>(null);

  const refreshRooms = useCallback(() => {
    if (refreshTimer.current) window.clearTimeout(refreshTimer.current);
    refreshTimer.current = window.setTimeout(() => {
      void groupchatApi.rooms()
        .then(list => {
          setRooms(list);
          setRoomsError(null);
        })
        .catch(err => {
          if (err instanceof GroupchatError && err.status === 401) setMe(null);
          else setRoomsError(t("groupchat.loadFailed"));
        });
    }, 120);
  }, [t]);

  useEffect(() => {
    let cancelled = false;
    groupchatApi.me()
      .then(user => { if (!cancelled) setMe(user); })
      .catch(() => { if (!cancelled) setMe(null); });
    return () => { cancelled = true; };
  }, []);

  useEffect(() => {
    if (!me) return;
    refreshRooms();
    const controller = new AbortController();
    subscribeGroupchatEvents("/api/events", () => refreshRooms(), {
      signal: controller.signal,
      onReconnect: refreshRooms,
    });
    const interval = window.setInterval(refreshRooms, 60_000);
    return () => {
      controller.abort();
      window.clearInterval(interval);
    };
  }, [me, refreshRooms]);

  if (me === undefined) {
    return <div className="gc-root grid place-items-center text-ui-label text-muted-foreground">…</div>;
  }
  if (me === null) {
    return (
      <div className="gc-root">
        <AuthForm onAuthed={user => setMe(user)} />
      </div>
    );
  }

  const privateRoom = rooms.find(room => room.kind === "private_agent") ?? null;
  const groupRooms = rooms.filter(room => room.kind !== "private_agent");
  const activeRoom = roomId !== null
    ? groupRooms.find(room => room.id === roomId) ?? null : null;
  const visibleRooms = groupRooms.filter(room =>
    !filter.trim() || room.title.toLowerCase().includes(filter.trim().toLowerCase()));
  const groupUnread = groupRooms.reduce((sum, room) => sum + room.unread, 0);

  const openCreated = (id: number) => {
    setDialog(null);
    refreshRooms();
    setTab("groups");
    onOpenRoom(id);
  };

  const logout = () => {
    void groupchatApi.logout().finally(() => {
      setMe(null);
      setRooms([]);
      setTab("private");
      onOpenRoom(null);
    });
  };

  const navItems: { id: TabKind; label: string; icon: React.ReactNode; badge?: number }[] = [
    { id: "private", label: t("groupchat.navPrivate"), icon: <Sparkle className="h-5 w-5" /> },
    { id: "groups", label: t("groupchat.navGroups"), icon: <MessageSquare className="h-5 w-5" />, badge: groupUnread },
    { id: "tools", label: t("groupchat.navTools"), icon: <Wrench className="h-5 w-5" /> },
    { id: "settings", label: t("groupchat.navSettings"), icon: <SettingsIcon className="h-5 w-5" /> },
  ];

  return (
    <div className="gc-root flex min-h-0 w-full flex-col">
      <div className="flex min-h-0 min-w-0 flex-1">
      {tab === "private" && (
        privateRoom ? (
          <GroupChatRoom
            key={privateRoom.id}
            room={privateRoom}
            me={me}
            onBack={() => setTab("groups")}
            onRoomsChanged={refreshRooms}
            onLeft={refreshRooms}
          />
        ) : (
          <div className="grid flex-1 place-items-center px-6 text-center">
            <div className="flex flex-col items-center gap-3">
              <img src="/brand/daisy_mark.svg" alt="" className="h-16 w-16 opacity-90" draggable={false} />
              <p className="text-ui-body text-muted-foreground">{roomsError ?? "…"}</p>
            </div>
          </div>
        )
      )}
      {tab === "tools" && <ToolsPage />}
      {tab === "settings" && (
        <SettingsPage
          me={me}
          onProfileChanged={user => { setMe(user); refreshRooms(); }}
          onLogout={logout}
        />
      )}
      {tab === "groups" && (<>
      <aside
        className={cn(
          "min-h-0 w-full shrink-0 flex-col border-e border-border/60 bg-[hsl(var(--sidebar))] md:flex md:w-80",
          activeRoom ? "hidden" : "flex",
        )}
        aria-label={t("groupchat.rooms")}
      >
        <div className="flex shrink-0 items-center gap-2 px-3 pb-2 pt-3">
          <Avatar name={me.display_name} color={me.color} size="sm" userId={me.id} hasAvatar={me.has_avatar} avatarVersion={me.avatar_updated_at} />
          <div className="min-w-0 flex-1">
            <p className="truncate text-ui-heading">{t("groupchat.title")}</p>
            <p className="truncate text-ui-micro text-muted-foreground">{me.display_name} @{me.username}</p>
          </div>
        </div>
        <div className="flex shrink-0 gap-1.5 px-3 pb-2">
          <Button type="button" size="sm" variant="outline" className="flex-1" onClick={() => setDialog("create")}>
            <Plus className="me-1 h-3.5 w-3.5" />{t("groupchat.newGroup")}
          </Button>
          <Button type="button" size="sm" variant="outline" className="flex-1" onClick={() => setDialog("join")}>
            {t("groupchat.joinByCode")}
          </Button>
          <Button type="button" size="sm" variant="outline" className="flex-1" onClick={() => setDialog("dm")}>
            {t("groupchat.directMessage")}
          </Button>
        </div>
        <div className="shrink-0 px-3 pb-2">
          <div className="relative">
            <SearchIcon className="pointer-events-none absolute start-2.5 top-1/2 h-3.5 w-3.5 -translate-y-1/2 text-muted-foreground" />
            <Input
              value={filter}
              onChange={e => setFilter(e.target.value)}
              placeholder={t("groupchat.searchRooms")}
              aria-label={t("groupchat.searchRooms")}
              className="h-8 ps-8 text-ui-label"
            />
          </div>
        </div>
        <div className="min-h-0 flex-1 overflow-y-auto overscroll-contain px-2 pb-[max(0.5rem,env(safe-area-inset-bottom))]">
          {roomsError && (
            <div className="px-2 py-6 text-center">
              <p role="alert" className="text-ui-label text-destructive">{roomsError}</p>
              <Button type="button" size="sm" variant="outline" className="mt-2" onClick={refreshRooms}>
                {t("groupchat.retry")}
              </Button>
            </div>
          )}
          {!roomsError && visibleRooms.length === 0 && (
            <p className="px-3 py-8 text-center text-ui-label text-muted-foreground">{t("groupchat.noRooms")}</p>
          )}
          {visibleRooms.map(room => {
            const active = room.id === roomId;
            const preview = room.last_msg
              ? `${room.last_sender && room.kind === "group" ? `${room.last_sender}：` : ""}${room.last_msg}`
              : "";
            return (
              <button
                key={room.id}
                type="button"
                data-active={active}
                aria-current={active ? "page" : undefined}
                onClick={() => onOpenRoom(room.id)}
                className="gc-room-row flex w-full items-center gap-2.5 rounded-panel px-2.5 py-2.5 text-start hover:bg-[hsl(var(--sidebar-accent))]"
              >
                <span className="relative shrink-0">
                  {roomAvatar(room, me.id)}
                  {room.kind === "private_dm" && room.members.some(m => m.id !== me.id && m.online) && (
                    <span aria-hidden className="absolute -bottom-0.5 -end-0.5 h-2.5 w-2.5 rounded-full border-2 border-[hsl(var(--sidebar))] bg-emerald-500" />
                  )}
                </span>
                <span className="min-w-0 flex-1">
                  <span className="flex items-baseline gap-2">
                    <span className={cn("min-w-0 flex-1 truncate text-ui-body", room.unread > 0 && "font-semibold")}>
                      {room.title}
                    </span>
                    <span className="shrink-0 text-ui-micro text-muted-foreground">
                      {formatListTime(room.last_at, t("groupchat.today"), t("groupchat.yesterday"))}
                    </span>
                  </span>
                  <span className="mt-0.5 flex items-center gap-2">
                    <span className={cn(
                      "min-w-0 flex-1 truncate text-ui-label",
                      room.mentioned ? "font-medium text-[var(--style-accent,#1A5FAF)]" : "text-muted-foreground",
                    )}>
                      {room.mentioned ? `[${t("groupchat.mentioned")}] ` : ""}{preview}
                    </span>
                    {room.unread > 0 && (
                      <span className="gc-unread-badge grid h-5 min-w-5 shrink-0 place-items-center rounded-full px-1.5 text-ui-micro font-semibold">
                        {room.unread > 99 ? "99+" : room.unread}
                      </span>
                    )}
                  </span>
                </span>
              </button>
            );
          })}
        </div>
      </aside>

      <div className={cn("min-h-0 min-w-0 flex-1 flex-col md:flex", activeRoom ? "flex" : "hidden")}>
        {activeRoom ? (
          <GroupChatRoom
            key={activeRoom.id}
            room={activeRoom}
            me={me}
            onBack={() => onOpenRoom(null)}
            onRoomsChanged={refreshRooms}
            onLeft={() => {
              refreshRooms();
              onOpenRoom(null);
            }}
          />
        ) : (
          <div className="grid h-full place-items-center px-6 text-center">
            <div className="flex flex-col items-center gap-3">
              <img src="/brand/daisy_mark.svg" alt="" className="h-16 w-16 opacity-90" draggable={false} />
              <p className="max-w-xs text-ui-body text-muted-foreground">{t("groupchat.noRooms")}</p>
            </div>
          </div>
        )}
      </div>
      </>)}
      </div>

      <nav
        aria-label={t("groupchat.title")}
        className="flex shrink-0 items-stretch justify-around border-t border-border/60 bg-card/95 pb-[env(safe-area-inset-bottom)] backdrop-blur"
      >
        {navItems.map(item => (
          <button
            key={item.id}
            type="button"
            aria-current={tab === item.id ? "page" : undefined}
            onClick={() => setTab(item.id)}
            className={cn(
              "relative flex min-w-0 flex-1 flex-col items-center gap-0.5 px-2 py-2 text-ui-micro",
              tab === item.id
                ? "font-semibold text-[var(--style-accent,#1A5FAF)]"
                : "text-muted-foreground hover:text-foreground",
            )}
          >
            {item.icon}
            <span className="truncate">{item.label}</span>
            {!!item.badge && item.badge > 0 && (
              <span className="gc-unread-badge absolute end-[calc(50%-1.4rem)] top-1 grid h-4 min-w-4 place-items-center rounded-full px-1 text-[0.625rem] font-semibold">
                {item.badge > 99 ? "99+" : item.badge}
              </span>
            )}
          </button>
        ))}
      </nav>

      {dialog === "create" && (
        <TextPromptDialog
          title={t("groupchat.newGroup")}
          label={t("groupchat.groupTitle")}
          submitLabel={t("groupchat.create")}
          onClose={() => setDialog(null)}
          onSubmit={async title => {
            const { room_id } = await groupchatApi.createRoom(title);
            openCreated(room_id);
          }}
        />
      )}
      {dialog === "join" && (
        <TextPromptDialog
          title={t("groupchat.joinByCode")}
          label={t("groupchat.inviteCode")}
          submitLabel={t("groupchat.join")}
          onClose={() => setDialog(null)}
          onSubmit={async code => {
            const { room_id } = await groupchatApi.joinRoom(code.trim());
            openCreated(room_id);
          }}
        />
      )}
      {dialog === "dm" && (
        <DmDialog me={me} onClose={() => setDialog(null)} onOpen={openCreated} />
      )}
    </div>
  );
}

function AuthForm({ onAuthed }: { onAuthed: (user: GcUser) => void }) {
  const { t } = useTranslation();
  const [mode, setMode] = useState<"login" | "register">("login");
  const [username, setUsername] = useState("");
  const [password, setPassword] = useState("");
  const [displayName, setDisplayName] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const submit = async (event: React.FormEvent) => {
    event.preventDefault();
    setBusy(true);
    setError(null);
    try {
      const user = mode === "login"
        ? await groupchatApi.login(username.trim(), password)
        : await groupchatApi.register(username.trim(), password, displayName.trim() || username.trim());
      onAuthed(user);
    } catch (err) {
      setError(err instanceof GroupchatError && err.message !== "network" ? err.message : t("groupchat.loadFailed"));
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="grid h-full place-items-center overflow-y-auto px-4 py-8">
      <form onSubmit={submit} className="w-full max-w-sm rounded-modal border border-border/60 bg-card p-6 shadow-sm">
        <div className="mb-5 flex flex-col items-center gap-2 text-center">
          <img src="/brand/daisy_mark.svg" alt="daisy" className="h-14 w-14" draggable={false} />
          <h2 className="text-title">{t("groupchat.title")}</h2>
          <p className="text-ui-label text-muted-foreground">
            {mode === "login" ? t("groupchat.loginSubtitle") : t("groupchat.registerSubtitle")}
          </p>
        </div>
        <div className="flex flex-col gap-3">
          <label className="flex flex-col gap-1 text-ui-label">
            {t("groupchat.username")}
            <Input autoFocus autoComplete="username" value={username}
              onChange={e => setUsername(e.target.value)} required />
            {mode === "register" && <span className="text-ui-micro text-muted-foreground">{t("groupchat.usernameHint")}</span>}
          </label>
          {mode === "register" && (
            <label className="flex flex-col gap-1 text-ui-label">
              {t("groupchat.displayName")}
              <Input autoComplete="nickname" value={displayName} onChange={e => setDisplayName(e.target.value)} />
            </label>
          )}
          <label className="flex flex-col gap-1 text-ui-label">
            {t("groupchat.password")}
            <Input type="password" autoComplete={mode === "login" ? "current-password" : "new-password"}
              value={password} onChange={e => setPassword(e.target.value)} required />
            {mode === "register" && <span className="text-ui-micro text-muted-foreground">{t("groupchat.passwordHint")}</span>}
          </label>
          {error && <p role="alert" className="text-ui-label text-destructive">{error}</p>}
          <Button type="submit" disabled={busy || !username.trim() || !password} className="mt-1 w-full">
            {mode === "login" ? t("groupchat.login") : t("groupchat.register")}
          </Button>
          <Button type="button" variant="ghost" className="w-full"
            onClick={() => { setMode(mode === "login" ? "register" : "login"); setError(null); }}>
            {mode === "login" ? t("groupchat.noAccount") : t("groupchat.hasAccount")}
          </Button>
        </div>
      </form>
    </div>
  );
}

function TextPromptDialog({ title, label, submitLabel, onClose, onSubmit }: {
  title: string;
  label: string;
  submitLabel: string;
  onClose: () => void;
  onSubmit: (value: string) => Promise<void>;
}) {
  const { t } = useTranslation();
  const [value, setValue] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  return (
    <Dialog open onOpenChange={open => { if (!open) onClose(); }}>
      <DialogContent className="max-w-sm">
        <DialogTitle>{title}</DialogTitle>
        <form
          className="flex flex-col gap-3"
          onSubmit={async event => {
            event.preventDefault();
            if (!value.trim()) return;
            setBusy(true);
            setError(null);
            try {
              await onSubmit(value.trim());
            } catch (err) {
              setError(err instanceof GroupchatError && err.message !== "network" ? err.message : t("groupchat.loadFailed"));
              setBusy(false);
            }
          }}
        >
          <label className="flex flex-col gap-1 text-ui-label">
            {label}
            <Input autoFocus value={value} onChange={e => setValue(e.target.value)} maxLength={120} />
          </label>
          {error && <p role="alert" className="text-ui-label text-destructive">{error}</p>}
          <div className="flex justify-end gap-2">
            <Button type="button" variant="ghost" onClick={onClose}>{t("groupchat.cancel")}</Button>
            <Button type="submit" disabled={busy || !value.trim()}>{submitLabel}</Button>
          </div>
        </form>
      </DialogContent>
    </Dialog>
  );
}

function DmDialog({ me, onClose, onOpen }: {
  me: GcUser;
  onClose: () => void;
  onOpen: (roomId: number) => void;
}) {
  const { t } = useTranslation();
  const [users, setUsers] = useState<GcUser[] | null>(null);
  const [query, setQuery] = useState("");
  const [error, setError] = useState<string | null>(null);
  useEffect(() => {
    let cancelled = false;
    groupchatApi.users()
      .then(list => { if (!cancelled) setUsers(list.filter(u => u.id !== me.id)); })
      .catch(() => { if (!cancelled) setError(t("groupchat.loadFailed")); });
    return () => { cancelled = true; };
  }, [me.id, t]);
  const visible = (users ?? []).filter(user =>
    !query.trim()
    || user.display_name.toLowerCase().includes(query.trim().toLowerCase())
    || user.username.toLowerCase().includes(query.trim().toLowerCase()));
  return (
    <Dialog open onOpenChange={open => { if (!open) onClose(); }}>
      <DialogContent className="max-w-sm">
        <DialogTitle>{t("groupchat.directMessage")}</DialogTitle>
        <Input autoFocus value={query} onChange={e => setQuery(e.target.value)}
          placeholder={t("groupchat.searchUsers")} aria-label={t("groupchat.searchUsers")} />
        {error && <p role="alert" className="text-ui-label text-destructive">{error}</p>}
        <div className="max-h-[50dvh] overflow-y-auto">
          {users !== null && visible.length === 0 && (
            <p className="py-6 text-center text-ui-label text-muted-foreground">{t("groupchat.noUsers")}</p>
          )}
          {visible.map(user => (
            <button key={user.id} type="button"
              className="flex w-full items-center gap-2.5 rounded-control px-2.5 py-2 text-start hover:bg-accent"
              onClick={() => {
                void groupchatApi.openDm(user.id)
                  .then(({ room_id }) => onOpen(room_id))
                  .catch(err => setError(err instanceof GroupchatError && err.message !== "network" ? err.message : t("groupchat.loadFailed")));
              }}>
              <Avatar name={user.display_name} color={user.color} size="sm" userId={user.id} hasAvatar={user.has_avatar} avatarVersion={user.avatar_updated_at} />
              <span className="min-w-0">
                <span className="block truncate text-ui-body">{user.display_name}</span>
                <span className="block truncate text-ui-micro text-muted-foreground">@{user.username}</span>
              </span>
            </button>
          ))}
        </div>
      </DialogContent>
    </Dialog>
  );
}
