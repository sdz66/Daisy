import { isAppsSection, SETTINGS_SECTION_KEYS, type SettingsFocusTarget, type SettingsSectionKey } from "@/components/settings/contracts";

export const RESTART_STARTED_KEY = "daisy-webui.restartStartedAt";
export const RESTART_ROUTE_KEY = "daisy-webui.restartRoute";
const RESTART_ROUTE_TTL_MS = 5 * 60 * 1000;

export type ShellView = "overview" | "chat" | "settings" | "apps" | "automations" | "remote" | "groupchat";
export type ShellRoute = {
  view: ShellView;
  activeKey: string | null;
  settingsSection: SettingsSectionKey;
  settingsFocus?: SettingsFocusTarget;
  temporary?: boolean;
  landing?: boolean;
  /** Open groupchat room id (view === "groupchat"); null shows the room list. */
  groupRoomId?: number | null;
};

export function defaultShellRoute(): ShellRoute {
  return { view: "chat", activeKey: null, settingsSection: "overview" };
}

export function overviewShellRoute(): ShellRoute {
  return { view: "overview", activeKey: null, settingsSection: "overview" };
}

export function shellViewForSettingsSection(section: SettingsSectionKey): ShellView {
  if (isAppsSection(section)) return "apps";
  return section === "automations" ? section : "settings";
}

export function changesSettingsSurface(current: ShellRoute, next: ShellRoute): boolean {
  return !["chat", "overview", "remote", "groupchat"].includes(current.view) &&
    (current.view !== next.view || current.settingsSection !== next.settingsSection);
}

export function rememberRestartRoute(): void {
  if (typeof window === "undefined") return;
  try {
    window.localStorage.setItem(RESTART_ROUTE_KEY, window.location.hash || "#/new");
  } catch { /* Storage may be disabled. */ }
}

function writeHash(hash: string, state: unknown, replace: boolean) {
  const { history, location } = window;
  history[replace ? "replaceState" : "pushState"](state, "", location.pathname + location.search + hash);
}

function readHash() {
  const hash = window.location.hash.replace(/^#/, "");
  if (hash && hash !== "/" && hash !== "/new") return hash;
  try {
    const { localStorage } = window;
    const started = Number(localStorage.getItem(RESTART_STARTED_KEY));
    const saved = localStorage.getItem(RESTART_ROUTE_KEY);
    localStorage.removeItem(RESTART_ROUTE_KEY);
    if (!started || !saved || Date.now() - started > RESTART_ROUTE_TTL_MS) return hash;
    const restored = saved.replace(/^#/, "");
    writeHash(`#${restored}`, null, true);
    return restored;
  } catch {
    return hash;
  }
}

export function readShellRoute(): ShellRoute {
  const chat = defaultShellRoute();
  if (typeof window === "undefined") return chat;
  const hash = readHash();
  if (!hash || hash === "/") return { ...chat, landing: true };
  const [path, query] = hash.split("?", 2);
  const temporary = path.startsWith("/temporary/");
  if (temporary || path.startsWith("/chat/")) {
    try {
      const id = decodeURIComponent(path.slice(path.indexOf("/", 1) + 1)).trim();
      if (!id) return chat;
      return temporary ? { ...chat, activeKey: `websocket:${id}`, temporary } : { ...chat, activeKey: id };
    } catch {
      return chat;
    }
  }

  const groupchat = path === "/groupchat" || path.startsWith("/groupchat/");
  const params = new URLSearchParams(query);
  const saved: unknown = window.history.state?.daisyReturnChat;
  const back = saved && typeof saved === "object" && "hash" in saved && saved.hash === window.location.hash ? saved : null;
  const origin = {
    activeKey: params.get("chat")?.trim() || (back && "key" in back && typeof back.key === "string" ? back.key : null),
    temporary: !!back && "temporary" in back && back.temporary === true,
  };
  const requested = params.get("section");
  const section = SETTINGS_SECTION_KEYS.find(key => key === requested) ?? "overview";
  if (groupchat) {
    const raw = path.slice("/groupchat".length).replace(/^\//, "");
    const roomId = /^\d+$/.test(raw) ? Number(raw) : null;
    return { ...origin, view: "groupchat", settingsSection: "overview", groupRoomId: roomId };
  }
  switch (path) {
    case "/overview": return { ...overviewShellRoute(), ...origin };
    case "/remote": return { ...origin, view: "remote", settingsSection: "overview" };
    case "/apps": return { ...origin, view: "apps", settingsSection: isAppsSection(section) ? section : "apps" };
    case "/skills": return { ...origin, view: "apps", settingsSection: "skills" };
    case "/channels": return { ...origin, view: "apps", settingsSection: "channels" };
    case "/automations": return { ...origin, view: "automations", settingsSection: "automations" };
    case "/settings": {
      const focus = params.get("focus");
      let settingsFocus: SettingsFocusTarget | undefined;
      if (section === "advanced" && (focus === "sandbox" || focus === "sandbox-launcher")) settingsFocus = focus;
      if (section === "models" && focus?.startsWith("image-input:")) settingsFocus = focus as `image-input:${string}`;
      return { ...origin, view: shellViewForSettingsSection(section), settingsSection: section, settingsFocus };
    }
    default: return chat;
  }
}

function shellRouteHash({ view, activeKey, temporary, settingsSection, settingsFocus, groupRoomId }: ShellRoute): string {
  if (view === "chat") {
    if (temporary && activeKey?.startsWith("websocket:")) {
      return `#/temporary/${encodeURIComponent(activeKey.slice("websocket:".length))}`;
    }
    return activeKey ? `#/chat/${encodeURIComponent(activeKey)}` : "#/new";
  }
  const params = new URLSearchParams();
  if (view === "groupchat") {
    if (activeKey) params.set("chat", activeKey);
    const base = groupRoomId ? `#/groupchat/${groupRoomId}` : "#/groupchat";
    return params.toString() ? `${base}?${params}` : base;
  }
  if ((view === "settings" && settingsSection !== "overview") || (view === "apps" && settingsSection !== "apps")) {
    params.set("section", settingsSection);
    if (view === "settings" && settingsFocus) params.set("focus", settingsFocus);
  }
  return `#/${view}${params.toString() ? `?${params}` : ""}`;
}

export function shellRouteKey(route: ShellRoute): string {
  return `${shellRouteHash(route)}|${route.landing ? "1" : "0"}|${route.activeKey ?? ""}|${route.temporary ? "1" : "0"}|${route.settingsFocus ?? ""}|${route.groupRoomId ?? ""}`;
}

export function writeShellRoute(route: ShellRoute, replace = false): void {
  if (typeof window === "undefined") return;
  const hash = shellRouteHash(route);
  const daisyReturnChat = route.view === "chat" ? null : { hash, key: route.activeKey, temporary: route.temporary === true };
  writeHash(hash, { ...window.history.state, daisyReturnChat }, replace || window.location.hash === hash);
}
