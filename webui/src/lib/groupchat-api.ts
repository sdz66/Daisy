// Groupchat API client. The groupchat service runs beside the gateway on
// port 8766 of the same host; auth is a Bearer token kept in localStorage
// (cookies do not travel cleanly across ports). Override the base for
// development with localStorage["daisy-groupchat.baseUrl"].

export interface GcUser {
  id: number;
  username: string;
  display_name: string;
  color: string;
  has_avatar?: boolean;
  avatar_updated_at?: number;
}

export interface GcCapability {
  id: string;
  name: string;
  description: string;
  enabled: boolean;
}

export interface GcCapabilities {
  tools: GcCapability[];
  skills: GcCapability[];
  model: string;
  note: string;
}

export interface GcMember extends GcUser {
  role: string;
  last_read_message_id: number;
  online: boolean;
}

export type GcRoomKind = "group" | "private_dm" | "private_agent";

export interface GcRoom {
  id: number;
  kind: GcRoomKind;
  title: string;
  announcement: string;
  my_role: string;
  unread: number;
  mentioned: boolean;
  last_msg: string;
  last_sender: string;
  last_at: number | null;
  last_id: number;
  members: GcMember[];
}

export interface GcFile {
  id: number;
  name: string;
  mime: string;
  size: number;
}

export interface GcReaction {
  emoji: string;
  count: number;
  users: number[];
}

export interface GcMessage {
  id: number;
  room_id: number;
  sender_id: number;
  sender_name: string;
  kind: string; // "text" | "file" | "error" | ...
  content: string;
  created_at: number; // epoch seconds
  file: GcFile | null;
  recalled: boolean;
  reply_to: { id: number; sender_name: string; content: string } | null;
  reactions: GcReaction[];
  mentions: string[];
  client_msg_id: string | null;
  read_by: number[];
  read_count: number;
}

export type GcEvent =
  | { type: "message"; message: GcMessage }
  | { type: "room_message"; room_id: number; message: GcMessage }
  | { type: "room_update"; room_id: number; title?: string }
  | { type: "typing"; room_id?: number; user_id?: number; sender_name: string }
  | { type: "read"; room_id: number; user_id: number; message_id: number }
  | { type: "recall" | "reaction"; room_id: number; message: GcMessage }
  | { type: "announcement"; room_id: number; announcement: string }
  | { type: "member_left"; room_id: number; user_id: number }
  | { type: string; [key: string]: unknown };

const TOKEN_KEY = "daisy-groupchat.token";
const BASE_KEY = "daisy-groupchat.baseUrl";

export function groupchatBaseUrl(): string {
  try {
    const override = window.localStorage.getItem(BASE_KEY)?.trim();
    if (override) return override.replace(/\/+$/, "");
  } catch { /* storage unavailable */ }
  return `${window.location.origin}/gc-api`;
}

export function getGroupchatToken(): string | null {
  try {
    return window.localStorage.getItem(TOKEN_KEY);
  } catch {
    return null;
  }
}

function setGroupchatToken(token: string | null) {
  try {
    if (token) window.localStorage.setItem(TOKEN_KEY, token);
    else window.localStorage.removeItem(TOKEN_KEY);
  } catch { /* storage unavailable */ }
}

export class GroupchatError extends Error {
  status: number;
  constructor(message: string, status: number) {
    super(message);
    this.status = status;
  }
}

async function request<T>(path: string, init: RequestInit = {}): Promise<T> {
  const token = getGroupchatToken();
  const headers = new Headers(init.headers);
  if (token) headers.set("Authorization", `Bearer ${token}`);
  if (init.body && typeof init.body === "string") headers.set("Content-Type", "application/json");
  let response: Response;
  try {
    response = await fetch(`${groupchatBaseUrl()}${path}`, { ...init, headers, credentials: "omit" });
  } catch {
    throw new GroupchatError("network", 0);
  }
  const data = (await response.json().catch(() => ({}))) as Record<string, unknown>;
  if (!response.ok) {
    if (response.status === 401) setGroupchatToken(null);
    throw new GroupchatError(typeof data.error === "string" ? data.error : `HTTP ${response.status}`, response.status);
  }
  return data as T;
}

const post = <T>(path: string, body?: unknown) =>
  request<T>(path, { method: "POST", body: body === undefined ? undefined : JSON.stringify(body) });

interface AuthResponse { user: GcUser; token?: string }

export const groupchatApi = {
  async register(username: string, password: string, displayName: string): Promise<GcUser> {
    const data = await post<AuthResponse>("/api/register", { username, password, display_name: displayName });
    if (data.token) setGroupchatToken(data.token);
    return data.user;
  },
  async login(username: string, password: string): Promise<GcUser> {
    const data = await post<AuthResponse>("/api/login", { username, password });
    if (data.token) setGroupchatToken(data.token);
    return data.user;
  },
  async logout(): Promise<void> {
    try {
      await post("/api/logout");
    } finally {
      setGroupchatToken(null);
    }
  },
  async me(): Promise<GcUser | null> {
    if (!getGroupchatToken()) return null;
    const data = await request<{ user: GcUser | null }>("/api/me");
    return data.user;
  },
  updateProfile: (displayName: string) =>
    post<{ user: GcUser }>("/api/me/profile", { display_name: displayName }).then(d => d.user),
  async uploadAvatar(file: File): Promise<GcUser> {
    const token = getGroupchatToken();
    const response = await fetch(`${groupchatBaseUrl()}/api/me/avatar`, {
      method: "POST",
      headers: {
        "Content-Type": file.type || "image/png",
        ...(token ? { Authorization: `Bearer ${token}` } : {}),
      },
      body: file,
      credentials: "omit",
    });
    const data = (await response.json().catch(() => ({}))) as Record<string, unknown>;
    if (!response.ok) {
      throw new GroupchatError(typeof data.error === "string" ? data.error : `HTTP ${response.status}`, response.status);
    }
    return data.user as GcUser;
  },
  async avatarBlob(userId: number): Promise<Blob> {
    const token = getGroupchatToken();
    const response = await fetch(`${groupchatBaseUrl()}/api/users/${userId}/avatar`, {
      headers: token ? { Authorization: `Bearer ${token}` } : undefined,
      credentials: "omit",
    });
    if (!response.ok) throw new GroupchatError(`HTTP ${response.status}`, response.status);
    return response.blob();
  },
  capabilities: () => request<GcCapabilities>("/api/capabilities"),
  setCapability: (kind: "tool" | "skill", id: string, enabled: boolean) =>
    post<GcCapabilities>("/api/capabilities", { kind, id, enabled }),
  rooms: () => request<{ rooms: GcRoom[] }>("/api/rooms").then(d => d.rooms),
  users: () => request<{ users: GcUser[] }>("/api/users").then(d => d.users),
  createRoom: (title: string) => post<{ room_id: number }>("/api/rooms", { title }),
  joinRoom: (code: string) => post<{ room_id: number; title: string }>("/api/rooms/join", { code }),
  openDm: (userId: number) => post<{ room_id: number }>("/api/dm", { user_id: userId }),
  messages: (roomId: number, opts: { after?: number; before?: number } = {}) => {
    const params = new URLSearchParams();
    if (opts.after) params.set("after", String(opts.after));
    if (opts.before) params.set("before", String(opts.before));
    const query = params.toString();
    return request<{ messages: GcMessage[] }>(`/api/rooms/${roomId}/messages${query ? `?${query}` : ""}`)
      .then(d => d.messages);
  },
  sendMessage: (roomId: number, content: string, clientMsgId: string, replyToId?: number | null) =>
    post<{ message: GcMessage; agent_triggered: boolean }>(`/api/rooms/${roomId}/messages`, {
      content,
      client_msg_id: clientMsgId,
      ...(replyToId ? { reply_to_id: replyToId } : {}),
    }),
  uploadFile: (roomId: number, file: File) => {
    const form = new FormData();
    form.append("file", file, file.name);
    return request<{ message: GcMessage }>(`/api/rooms/${roomId}/files`, { method: "POST", body: form });
  },
  async fileBlob(fileId: number): Promise<Blob> {
    const token = getGroupchatToken();
    const response = await fetch(`${groupchatBaseUrl()}/api/files/${fileId}`, {
      headers: token ? { Authorization: `Bearer ${token}` } : undefined,
      credentials: "omit",
    });
    if (!response.ok) throw new GroupchatError(`HTTP ${response.status}`, response.status);
    return response.blob();
  },
  async previewBlob(roomId: number, path: string): Promise<Blob> {
    const token = getGroupchatToken();
    const encoded = path.split("/").map(encodeURIComponent).join("/");
    const response = await fetch(
      `${groupchatBaseUrl()}/api/rooms/${roomId}/preview/${encoded}`,
      {
        headers: token ? { Authorization: `Bearer ${token}` } : undefined,
        credentials: "omit",
      },
    );
    if (!response.ok) throw new GroupchatError(`HTTP ${response.status}`, response.status);
    return response.blob();
  },
  invite: (roomId: number) => post<{ code: string; expires_in_days: number }>(`/api/rooms/${roomId}/invite`),
  markRead: (roomId: number, messageId?: number) =>
    post(`/api/rooms/${roomId}/read`, messageId ? { message_id: messageId } : {}),
  typing: (roomId: number) => post(`/api/rooms/${roomId}/typing`),
  setAnnouncement: (roomId: number, announcement: string) =>
    post(`/api/rooms/${roomId}/announcement`, { announcement }),
  rename: (roomId: number, title: string) => post(`/api/rooms/${roomId}/rename`, { title }),
  kick: (roomId: number, userId: number) => post(`/api/rooms/${roomId}/kick`, { user_id: userId }),
  transfer: (roomId: number, userId: number) => post(`/api/rooms/${roomId}/transfer`, { user_id: userId }),
  leave: (roomId: number) => post(`/api/rooms/${roomId}/leave`),
  recall: (messageId: number) => post<{ message: GcMessage }>(`/api/messages/${messageId}/recall`),
  react: (messageId: number, emoji: string) =>
    post<{ message: GcMessage }>(`/api/messages/${messageId}/reactions`, { emoji }),
  search: (roomId: number, q: string) =>
    request<{ messages: GcMessage[] }>(`/api/rooms/${roomId}/search?q=${encodeURIComponent(q)}`)
      .then(d => d.messages),
};

/**
 * Subscribe to an SSE endpoint via fetch so the Bearer header can be sent.
 * Reconnects with backoff until aborted; `onReconnect` fires after a dropped
 * stream is re-established so callers can catch up on missed messages.
 */
export function subscribeGroupchatEvents(
  path: string,
  onEvent: (event: GcEvent) => void,
  options: { signal: AbortSignal; onReconnect?: () => void; onStatus?: (connected: boolean) => void },
): void {
  const { signal, onReconnect, onStatus } = options;
  let attempt = 0;
  let everConnected = false;

  const run = async () => {
    while (!signal.aborted) {
      try {
        const token = getGroupchatToken();
        const response = await fetch(`${groupchatBaseUrl()}${path}`, {
          headers: {
            Accept: "text/event-stream",
            ...(token ? { Authorization: `Bearer ${token}` } : {}),
          },
          credentials: "omit",
          signal,
        });
        if (response.status === 401) {
          setGroupchatToken(null);
          onStatus?.(false);
          return;
        }
        if (!response.ok || !response.body) throw new Error(`HTTP ${response.status}`);
        attempt = 0;
        onStatus?.(true);
        if (everConnected) onReconnect?.();
        everConnected = true;
        const reader = response.body.getReader();
        const decoder = new TextDecoder();
        let buffer = "";
        for (;;) {
          const { done, value } = await reader.read();
          if (done) break;
          buffer += decoder.decode(value, { stream: true });
          let index;
          while ((index = buffer.indexOf("\n\n")) >= 0) {
            const frame = buffer.slice(0, index);
            buffer = buffer.slice(index + 2);
            for (const line of frame.split("\n")) {
              if (!line.startsWith("data:")) continue;
              try {
                onEvent(JSON.parse(line.slice(5).trim()) as GcEvent);
              } catch { /* keepalive / malformed frame */ }
            }
          }
        }
      } catch {
        if (signal.aborted) return;
      }
      onStatus?.(false);
      attempt += 1;
      const delay = Math.min(15_000, 1000 * 2 ** Math.min(attempt, 4));
      await new Promise(resolve => setTimeout(resolve, delay));
    }
  };
  void run();
}
