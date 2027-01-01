import { http } from '@kit.NetworkKit';
import { preferences } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { fileIo } from '@kit.CoreFileKit';
import {
  GcCapabilities, GcEvent, GcMessage, GcRoom, GcUser
} from './Models';

function typed<T>(value: T): T { return value; }
const DEFAULT_SERVER = 'https://daisy-shan.duckdns.org';

interface AuthResponse { user: GcUser; token?: string }
interface RoomsResponse { rooms: GcRoom[] }
interface UsersResponse { users: GcUser[] }
interface MessagesResponse { messages: GcMessage[] }
interface SendResponse { message: GcMessage }
interface UserResponse { user?: GcUser }
interface RoomIdResponse { room_id: number }
interface InviteResponse { code: string; expires_in_days: number }
interface ErrorResponse { error?: string }
interface LoginBody { username: string; password: string }
interface RegisterBody { username: string; password: string; display_name: string }
interface ProfileBody { display_name: string }
interface CapabilityBody { kind: string; id: string; enabled: boolean }
interface TitleBody { title: string }
interface CodeBody { code: string }
interface UserIdBody { user_id: number }
interface MessageIdBody { message_id: number }
interface AnnouncementBody { announcement: string }
interface EmojiBody { emoji: string }
interface SendBody { content: string; client_msg_id: string; reply_to_id?: number }
interface EmptyBody { }
interface HttpHeaders {
  'Authorization'?: string;
  'Content-Type'?: string;
  'Accept'?: string;
  'X-Filename'?: string;
}

/**
 * Native ArkTS client for the existing daisy backend: groupchat API
 * under /gc-api, Bearer auth, SSE realtime events (user stream plus
 * per-room stream), raw-body file/avatar upload. No WebView anywhere
 * except HTML preview rendering.
 */
export class ApiClient {
  static shared: ApiClient = new ApiClient();
  serverUrl: string = DEFAULT_SERVER;
  token: string = '';
  cacheDir: string = '';
  private pref: preferences.Preferences | null = null;

  async init(context: Object, cacheDir: string): Promise<void> {
    this.cacheDir = cacheDir;
    try {
      this.pref = await preferences.getPreferences(context as never, 'daisy');
      const saved = await this.pref.get('serverUrl', DEFAULT_SERVER) as string;
      this.serverUrl = saved.length > 0 ? saved : DEFAULT_SERVER;
      this.token = await this.pref.get('token', '') as string;
    } catch (e) {
      // Preferences unavailable: fall back to defaults for this session.
    }
  }

  async saveSettings(): Promise<void> {
    if (this.pref === null) {
      return;
    }
    await this.pref.put('serverUrl', this.serverUrl);
    await this.pref.put('token', this.token);
    await this.pref.flush();
  }

  private base(): string {
    return this.serverUrl.replace(/\/+$/, '');
  }

  private authHeaders(): HttpHeaders {
    if (this.token.length > 0) {
      return typed<HttpHeaders>({ 'Authorization': `Bearer ${this.token}` });
    }
    return typed<HttpHeaders>({});
  }

  private jsonHeaders(): HttpHeaders {
    if (this.token.length > 0) {
      return typed<HttpHeaders>({
        'Authorization': `Bearer ${this.token}`,
        'Content-Type': 'application/json'
      });
    }
    return typed<HttpHeaders>({ 'Content-Type': 'application/json' });
  }


  
  private streamHeaders(): HttpHeaders {
    return typed<HttpHeaders>({
      'Accept': 'text/event-stream',
      'Authorization': `Bearer ${this.token}`
    });
  }

  private async request<T>(path: string, method: http.RequestMethod = http.RequestMethod.GET,
    body?: Object): Promise<T> {
    const req = http.createHttp();
    const headers = this.jsonHeaders();
    try {
      const resp = await req.request(`${this.base()}/gc-api${path}`, {
        method: method,
        header: headers,
        extraData: body !== undefined ? JSON.stringify(body) : undefined,
        connectTimeout: 15000,
        readTimeout: 30000
      });
      const text = resp.result as string;
      if (resp.responseCode < 200 || resp.responseCode >= 300) {
        let message = `HTTP ${resp.responseCode}`;
        try {
          const err = JSON.parse(text) as ErrorResponse;
          if (err.error !== undefined && err.error.length > 0) {
            message = err.error;
          }
        } catch (e) {
        }
        if (resp.responseCode === 401) {
          this.token = '';
          await this.saveSettings();
        }
        throw new Error(message);
      }
      return JSON.parse(text) as T;
    } finally {
      req.destroy();
    }
  }

  /** POST a raw binary body (file upload / avatar), JSON response. */
  private async requestRaw<T>(path: string, data: ArrayBuffer,
    mime: string, filename: string): Promise<T> {
    const req = http.createHttp();
    const merged: HttpHeaders = typed<HttpHeaders>({
      'Authorization': this.token.length > 0 ? `Bearer ${this.token}` : undefined,
      'Content-Type': mime,
      'X-Filename': filename.length > 0 ? filename : undefined
    });
    try {
      const resp = await req.request(`${this.base()}/gc-api${path}`, {
        method: http.RequestMethod.POST,
        header: merged,
        extraData: data,
        connectTimeout: 15000,
        readTimeout: 60000
      });
      const text = resp.result as string;
      if (resp.responseCode < 200 || resp.responseCode >= 300) {
        let message = `HTTP ${resp.responseCode}`;
        try {
          const err = JSON.parse(text) as ErrorResponse;
          if (err.error !== undefined && err.error.length > 0) {
            message = err.error;
          }
        } catch (e) {
        }
        throw new Error(message);
      }
      return JSON.parse(text) as T;
    } finally {
      req.destroy();
    }
  }

  /** Authenticated binary GET. Path is absolute on the server (starts /). */
  async fetchBinary(path: string): Promise<ArrayBuffer> {
    const req = http.createHttp();
    try {
      const resp = await req.request(`${this.base()}${path}`, {
        method: http.RequestMethod.GET,
        header: this.authHeaders(),
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        connectTimeout: 15000,
        readTimeout: 60000
      });
      if (resp.responseCode < 200 || resp.responseCode >= 300) {
        throw new Error(`加载失败 HTTP ${resp.responseCode}`);
      }
      return resp.result as ArrayBuffer;
    } finally {
      req.destroy();
    }
  }

  decodeText(data: ArrayBuffer): string {
    const decoder = new util.TextDecoder('utf-8', { ignoreBOM: true });
    return decoder.decodeToString(new Uint8Array(data));
  }

  /** Persist bytes into the app cache so Image/Video/AVPlayer can open them. */
  saveCache(name: string, data: ArrayBuffer): string {
    const safe = name.replace(/[^\w.\-]/g, '_');
    const path = `${this.cacheDir}/${safe}`;
    const file = fileIo.openSync(path,
      fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
    try {
      fileIo.writeSync(file.fd, data);
    } finally {
      fileIo.closeSync(file);
    }
    return path;
  }

  async login(username: string, password: string): Promise<GcUser> {
    const data = await this.request<AuthResponse>('/api/login', http.RequestMethod.POST,
      typed<LoginBody>({ username: username, password: password }));
    this.token = data.token ?? '';
    await this.saveSettings();
    return data.user;
  }

  async register(username: string, password: string, displayName: string): Promise<GcUser> {
    const data = await this.request<AuthResponse>('/api/register', http.RequestMethod.POST,
      typed<RegisterBody>({ username: username, password: password, display_name: displayName }));
    this.token = data.token ?? '';
    await this.saveSettings();
    return data.user;
  }

  async logout(): Promise<void> {
    try {
      await this.request<UserResponse>('/api/logout', http.RequestMethod.POST);
    } catch (e) {
    }
    this.token = '';
    await this.saveSettings();
  }

  async me(): Promise<GcUser | null> {
    const data = await this.request<UserResponse>('/api/me');
    return data.user ?? null;
  }

  async updateProfile(displayName: string): Promise<GcUser> {
    const data = await this.request<UserResponse>('/api/me/profile', http.RequestMethod.POST,
      typed<ProfileBody>({ display_name: displayName }));
    if (data.user === undefined) {
      throw new Error('更新失败');
    }
    return data.user;
  }

  async uploadAvatar(data: ArrayBuffer, mime: string): Promise<GcUser> {
    const resp = await this.requestRaw<UserResponse>('/api/me/avatar', data, mime, '');
    if (resp.user === undefined) {
      throw new Error('头像上传失败');
    }
    return resp.user;
  }

  async avatarBinary(userId: number): Promise<ArrayBuffer> {
    return this.fetchBinary(`/gc-api/api/users/${userId}/avatar`);
  }

  async capabilities(): Promise<GcCapabilities> {
    return this.request<GcCapabilities>('/api/capabilities');
  }

  async setCapability(kind: string, id: string, enabled: boolean): Promise<GcCapabilities> {
    return this.request<GcCapabilities>('/api/capabilities', http.RequestMethod.POST,
      typed<CapabilityBody>({ kind: kind, id: id, enabled: enabled }));
  }

  async rooms(): Promise<GcRoom[]> {
    const data = await this.request<RoomsResponse>('/api/rooms');
    return data.rooms;
  }

  async users(): Promise<GcUser[]> {
    const data = await this.request<UsersResponse>('/api/users');
    return data.users;
  }

  async createRoom(title: string): Promise<number> {
    const data = await this.request<RoomIdResponse>('/api/rooms', http.RequestMethod.POST,
      typed<TitleBody>({ title: title }));
    return data.room_id;
  }

  async joinRoom(code: string): Promise<number> {
    const data = await this.request<RoomIdResponse>('/api/rooms/join', http.RequestMethod.POST,
      typed<CodeBody>({ code: code }));
    return data.room_id;
  }

  async openDm(userId: number): Promise<number> {
    const data = await this.request<RoomIdResponse>('/api/dm', http.RequestMethod.POST,
      typed<UserIdBody>({ user_id: userId }));
    return data.room_id;
  }

  async messages(roomId: number, after?: number, before?: number): Promise<GcMessage[]> {
    let path = `/api/rooms/${roomId}/messages`;
    if (after !== undefined && after > 0) {
      path += `?after=${after}`;
    } else if (before !== undefined && before > 0) {
      path += `?before=${before}`;
    }
    const data = await this.request<MessagesResponse>(path);
    return data.messages;
  }

  async send(roomId: number, content: string, clientMsgId: string,
    replyToId: number): Promise<GcMessage> {
    const body: SendBody = { content: content, client_msg_id: clientMsgId };
    if (replyToId > 0) {
      body.reply_to_id = replyToId;
    }
    const data = await this.request<SendResponse>(`/api/rooms/${roomId}/messages`,
      http.RequestMethod.POST, body);
    return data.message;
  }

  /** Raw-body upload; backend reads name from ?name= and mime from header. */
  async uploadFile(roomId: number, name: string, mime: string,
    data: ArrayBuffer): Promise<GcMessage> {
    const resp = await this.requestRaw<SendResponse>(
      `/api/rooms/${roomId}/files?name=${encodeURIComponent(name)}`, data,
      mime, encodeURIComponent(name));
    return resp.message;
  }

  async fileBinary(fileId: number): Promise<ArrayBuffer> {
    return this.fetchBinary(`/gc-api/api/files/${fileId}`);
  }

  async previewBinary(path: string): Promise<ArrayBuffer> {
    return this.fetchBinary(path);
  }

  async invite(roomId: number): Promise<InviteResponse> {
    return this.request<InviteResponse>(`/api/rooms/${roomId}/invite`,
      http.RequestMethod.POST, typed<EmptyBody>({}));
  }

  async markRead(roomId: number, messageId: number): Promise<void> {
    try {
      await this.request<UserResponse>(`/api/rooms/${roomId}/read`,
        http.RequestMethod.POST, typed<MessageIdBody>({ message_id: messageId }));
    } catch (e) {
    }
  }

  async typing(roomId: number): Promise<void> {
    try {
      await this.request<UserResponse>(`/api/rooms/${roomId}/typing`,
        http.RequestMethod.POST, typed<EmptyBody>({}));
    } catch (e) {
    }
  }

  async setAnnouncement(roomId: number, announcement: string): Promise<void> {
    await this.request<UserResponse>(`/api/rooms/${roomId}/announcement`,
      http.RequestMethod.POST, typed<AnnouncementBody>({ announcement: announcement }));
  }

  async renameRoom(roomId: number, title: string): Promise<void> {
    await this.request<UserResponse>(`/api/rooms/${roomId}/rename`,
      http.RequestMethod.POST, typed<TitleBody>({ title: title }));
  }

  async kick(roomId: number, userId: number): Promise<void> {
    await this.request<UserResponse>(`/api/rooms/${roomId}/kick`,
      http.RequestMethod.POST, typed<UserIdBody>({ user_id: userId }));
  }

  async transfer(roomId: number, userId: number): Promise<void> {
    await this.request<UserResponse>(`/api/rooms/${roomId}/transfer`,
      http.RequestMethod.POST, typed<UserIdBody>({ user_id: userId }));
  }

  async leave(roomId: number): Promise<void> {
    await this.request<UserResponse>(`/api/rooms/${roomId}/leave`,
      http.RequestMethod.POST, typed<EmptyBody>({}));
  }

  async recall(messageId: number): Promise<GcMessage> {
    const data = await this.request<SendResponse>(`/api/messages/${messageId}/recall`,
      http.RequestMethod.POST, typed<EmptyBody>({}));
    return data.message;
  }

  async react(messageId: number, emoji: string): Promise<GcMessage> {
    const data = await this.request<SendResponse>(
      `/api/messages/${messageId}/reactions`, http.RequestMethod.POST, typed<EmojiBody>({ emoji: emoji }));
    return data.message;
  }

  async search(roomId: number, query: string): Promise<GcMessage[]> {
    const data = await this.request<MessagesResponse>(
      `/api/rooms/${roomId}/search?q=${encodeURIComponent(query)}`);
    return data.messages;
  }

  /**
   * SSE realtime events via streaming HTTP. One loop per stream key
   * ('user' or 'room-<id>'); reconnects with backoff until stopped.
   * onReconnect fires after a dropped stream is re-established so the
   * caller can catch up on missed messages, like the Web client.
   */
  private streams: Map<string, boolean> = new Map<string, boolean>();

  stopEvents(): void {
    this.streams.forEach((value: boolean, key: string) => {
      this.streams.set(key, false);
    });
  }

  stopRoomEvents(): void {
    this.streams.forEach((value: boolean, key: string) => {
      if (key.startsWith('room-')) {
        this.streams.set(key, false);
      }
    });
  }

  async streamEvents(path: string, key: string,
    onEvent: (event: GcEvent) => void,
    onReconnect: () => void): Promise<void> {
    this.streams.set(key, true);
    let everConnected = false;
    let attempt = 0;
    while (this.streams.get(key) === true && this.token.length > 0) {
      const req = http.createHttp();
      let buffer = '';
      const decoder = new util.TextDecoder('utf-8', { ignoreBOM: true });
      try {
        req.on('dataReceive', (data: ArrayBuffer) => {
          buffer += decoder.decodeToString(new Uint8Array(data), { stream: true });
          let idx = buffer.indexOf('\n');
          while (idx >= 0) {
            const line = buffer.substring(0, idx).trim();
            buffer = buffer.substring(idx + 1);
            if (line.startsWith('data:')) {
              try {
                onEvent(JSON.parse(line.substring(5).trim()) as GcEvent);
              } catch (e) {
              }
            }
            idx = buffer.indexOf('\n');
          }
        });
        const pending = req.requestInStream(`${this.base()}/gc-api${path}`, {
          method: http.RequestMethod.GET,
          header: this.streamHeaders(),
          connectTimeout: 15000,
          readTimeout: 0
        });
        if (everConnected) {
          onReconnect();
        }
        everConnected = true;
        attempt = 0;
        await pending;
      } catch (e) {
        const err = e as BusinessError;
        if (err.code === 401) {
          break;
        }
      } finally {
        req.off('dataReceive');
        req.destroy();
      }
      if (this.streams.get(key) === true) {
        attempt += 1;
        const delay = Math.min(15000, 1000 * Math.pow(2, Math.min(attempt, 4)));
        await new Promise<void>((resolve) => setTimeout(resolve, delay));
      }
    }
  }
}
