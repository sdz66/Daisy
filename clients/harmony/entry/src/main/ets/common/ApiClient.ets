import { http } from '@kit.NetworkKit';
import { preferences } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { GcCapabilities, GcMessage, GcRoom, GcUser } from './Models';

const DEFAULT_SERVER = 'https://daisy-shan.duckdns.org';

interface AuthResponse { user: GcUser; token?: string }
interface RoomsResponse { rooms: GcRoom[] }
interface MessagesResponse { messages: GcMessage[] }
interface SendResponse { message: GcMessage }
interface UserResponse { user?: GcUser }
interface RoomIdResponse { room_id: number }
interface ErrorResponse { error?: string }

/**
 * Native ArkTS client for the existing daisy backend:
 * groupchat API under /gc-api, Bearer auth, SSE realtime events.
 * No WebView anywhere except HTML preview rendering.
 */
export class ApiClient {
  static shared: ApiClient = new ApiClient();
  serverUrl: string = DEFAULT_SERVER;
  token: string = '';
  private pref: preferences.Preferences | null = null;

  async init(context: Object): Promise<void> {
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

  private async request<T>(path: string, method: http.RequestMethod = http.RequestMethod.GET,
    body?: Object): Promise<T> {
    const req = http.createHttp();
    const headers: Record<string, string> = { 'Content-Type': 'application/json' };
    if (this.token.length > 0) {
      headers['Authorization'] = `Bearer ${this.token}`;
    }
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

  async login(username: string, password: string): Promise<GcUser> {
    const data = await this.request<AuthResponse>('/api/login', http.RequestMethod.POST,
      { username: username, password: password });
    this.token = data.token ?? '';
    await this.saveSettings();
    return data.user;
  }

  async register(username: string, password: string, displayName: string): Promise<GcUser> {
    const data = await this.request<AuthResponse>('/api/register', http.RequestMethod.POST,
      { username: username, password: password, display_name: displayName });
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

  async rooms(): Promise<GcRoom[]> {
    const data = await this.request<RoomsResponse>('/api/rooms');
    return data.rooms;
  }

  async messages(roomId: number, after?: number): Promise<GcMessage[]> {
    let path = `/api/rooms/${roomId}/messages`;
    if (after !== undefined) {
      path += `?after=${after}`;
    }
    const data = await this.request<MessagesResponse>(path);
    return data.messages;
  }

  async send(roomId: number, content: string): Promise<GcMessage> {
    const data = await this.request<SendResponse>(`/api/rooms/${roomId}/messages`,
      http.RequestMethod.POST,
      { content: content, client_msg_id: `${Date.now()}-${Math.random()}` });
    return data.message;
  }

  async createRoom(title: string): Promise<number> {
    const data = await this.request<RoomIdResponse>('/api/rooms', http.RequestMethod.POST,
      { title: title });
    return data.room_id;
  }

  async joinRoom(code: string): Promise<number> {
    const data = await this.request<RoomIdResponse>('/api/rooms/join', http.RequestMethod.POST,
      { code: code });
    return data.room_id;
  }

  async markRead(roomId: number): Promise<void> {
    try {
      await this.request<UserResponse>(`/api/rooms/${roomId}/read`, http.RequestMethod.POST, {});
    } catch (e) {
    }
  }

  async capabilities(): Promise<GcCapabilities> {
    return this.request<GcCapabilities>('/api/capabilities');
  }

  async setCapability(kind: string, id: string, enabled: boolean): Promise<GcCapabilities> {
    return this.request<GcCapabilities>('/api/capabilities', http.RequestMethod.POST,
      { kind: kind, id: id, enabled: enabled });
  }

  async updateProfile(displayName: string): Promise<GcUser> {
    const data = await this.request<UserResponse>('/api/me/profile', http.RequestMethod.POST,
      { display_name: displayName });
    if (data.user === undefined) {
      throw new Error('更新失败');
    }
    return data.user;
  }

  /** Authenticated preview fetch; returns raw HTML/text for ArkWeb preview only. */
  async previewText(path: string): Promise<string> {
    const req = http.createHttp();
    const headers: Record<string, string> = {};
    if (this.token.length > 0) {
      headers['Authorization'] = `Bearer ${this.token}`;
    }
    try {
      const resp = await req.request(`${this.base()}${path}`, {
        method: http.RequestMethod.GET,
        header: headers,
        connectTimeout: 15000,
        readTimeout: 30000
      });
      if (resp.responseCode < 200 || resp.responseCode >= 300) {
        throw new Error(`预览加载失败 HTTP ${resp.responseCode}`);
      }
      return resp.result as string;
    } finally {
      req.destroy();
    }
  }

  avatarUrl(userId: number): string {
    return `${this.base()}/gc-api/api/users/${userId}/avatar`;
  }

  /**
   * SSE realtime events via streaming HTTP. Calls onEvent per frame;
   * reconnects with backoff until stop() flips the flag. Callers also
   * poll as a fallback, matching the iOS/Android clients.
   */
  private streaming: boolean = false;

  stopEvents(): void {
    this.streaming = false;
  }

  async streamEvents(onEvent: (event: Record<string, Object>) => void): Promise<void> {
    this.streaming = true;
    while (this.streaming && this.token.length > 0) {
      const req = http.createHttp();
      let buffer = '';
      try {
        req.on('dataReceive', (data: ArrayBuffer) => {
          buffer += String.fromCharCode(...new Uint8Array(data));
          let idx = buffer.indexOf('\n');
          while (idx >= 0) {
            const line = buffer.substring(0, idx).trim();
            buffer = buffer.substring(idx + 1);
            if (line.startsWith('data:')) {
              try {
                onEvent(JSON.parse(line.substring(5).trim()) as Record<string, Object>);
              } catch (e) {
              }
            }
            idx = buffer.indexOf('\n');
          }
        });
        await req.requestInStream(`${this.base()}/gc-api/api/events`, {
          method: http.RequestMethod.GET,
          header: {
            'Accept': 'text/event-stream',
            'Authorization': `Bearer ${this.token}`
          },
          connectTimeout: 15000,
          readTimeout: 0
        });
      } catch (e) {
        const err = e as BusinessError;
        if (err.code === 401) {
          break;
        }
      } finally {
        req.off('dataReceive');
        req.destroy();
      }
      if (this.streaming) {
        await new Promise<void>((resolve) => setTimeout(resolve, 3000));
      }
    }
  }
}
