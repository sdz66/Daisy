import { webview } from '@kit.ArkWeb';
import { KeyboardAvoidMode } from '@kit.ArkUI';
import { common, abilityAccessCtrl, Permissions } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { audio } from '@kit.AudioKit';
import { media } from '@kit.MediaKit';
import { ApiClient } from '../common/ApiClient';
import {
  displayText, formatClock, formatSize, GcCapabilities, GcEvent, GcFile, GcMember,
  GcCapability, GcMessage, GcReaction, GcReplyTo, GcRoom, GcUser, mimeForName,
  previewKind, previewLinks, PreviewLink
} from '../common/Models';

// Semantic color tokens: base/ = light, dark/ = dark (same names).
// The framework swaps values with the system color mode; no hardcoded
// light-only colors in the page (HarmonyOS dark-mode adaptation guide).
const BLUE: Resource = $r('app.color.brand');
const BLUE_LIGHT: Resource = $r('app.color.brand_light');
const YELLOW: Resource = $r('app.color.accent_yellow');
const INK: Resource = $r('app.color.text_primary');
const MUTED: Resource = $r('app.color.text_secondary');
const PAPER: Resource = $r('app.color.page_bg');
const GLASS: Resource = $r('app.color.glass');
const REACTION_EMOJIS: string[] = ['👍', '❤️', '😂', '🎉', '👀', '🙏'];

/** Drawn daisy flower mark: blue petals, yellow core. No text icons. */
@Component
struct DaisyMark {
  @Prop markSize: number = 28;

  build() {
    Stack() {
      ForEach([0, 60, 120, 180, 240, 300], (deg: number) => {
        Circle({ width: this.markSize * 0.42, height: this.markSize * 0.42 })
          .fill(BLUE_LIGHT)
          .offset({
            x: Math.cos(deg * Math.PI / 180) * this.markSize * 0.28,
            y: Math.sin(deg * Math.PI / 180) * this.markSize * 0.28
          })
      })
      Circle({ width: this.markSize * 0.4, height: this.markSize * 0.4 }).fill(YELLOW)
    }
    .width(this.markSize)
    .height(this.markSize)
  }
}

/** Drawn tab icons (shapes only): flower / bubbles / wrench / gear. */
@Component
struct TabIcon {
  @Prop kind: number = 1;
  @Prop active: boolean = false;

  build() {
    if (this.kind === 0) {
      DaisyMark({ markSize: 28 }).opacity(this.active ? 1 : 0.45)
    } else if (this.kind === 1) {
      Stack() {
        Rect({ width: 20, height: 15 }).fill(this.active ? BLUE : MUTED)
          .borderRadius(6).offset({ x: -4, y: -3 })
        Rect({ width: 17, height: 13 }).fill(this.active ? BLUE_LIGHT : $r('app.color.icon_inactive'))
          .borderRadius(6).offset({ x: 5, y: 5 })
      }.width(28).height(28)
    } else if (this.kind === 2) {
      Stack() {
        Rect({ width: 6, height: 20 }).fill(this.active ? BLUE : MUTED)
          .borderRadius(3).rotate({ angle: 40 })
        Circle({ width: 11, height: 11 }).fill(this.active ? BLUE : MUTED)
          .offset({ x: 7, y: -8 })
        Circle({ width: 5, height: 5 }).fill($r('app.color.card_bg')).offset({ x: 7, y: -8 })
      }.width(28).height(28)
    } else {
      Stack() {
        ForEach([0, 45, 90, 135], (deg: number) => {
          Rect({ width: 6, height: 24 }).fill(this.active ? BLUE : MUTED)
            .borderRadius(3).rotate({ angle: deg })
        })
        Circle({ width: 15, height: 15 }).fill(this.active ? BLUE : MUTED)
        Circle({ width: 7, height: 7 }).fill($r('app.color.card_bg'))
      }.width(28).height(28)
    }
  }
}

@Entry
@Component
struct Index {
  @State me: GcUser | null = null;
  @State rooms: GcRoom[] = [];
  @State tab: number = 0;
  @State loading: boolean = true;
  @State errorText: string = '';
  @State notice: string = '';
  // login form
  @State serverUrl: string = ApiClient.shared.serverUrl;
  @State username: string = '';
  @State password: string = '';
  @State displayName: string = '';
  @State registerMode: boolean = false;
  // room
  @State openRoom: GcRoom | null = null;
  @State messages: GcMessage[] = [];
  @State draft: string = '';
  @State replyTo: GcMessage | null = null;
  @State menuFor: GcMessage | null = null;
  @State typingNames: string[] = [];
  @State toolHint: string = '';
  @State connected: boolean = true;
  @State hasEarlier: boolean = false;
  @State highlightId: number = 0;
  // groups / dm
  @State roomFilter: string = '';
  @State newRoomTitle: string = '';
  @State joinCode: string = '';
  @State dmOpen: boolean = false;
  @State dmUsers: GcUser[] = [];
  @State dmFilter: string = '';
  // search + room settings overlays
  @State searchOpen: boolean = false;
  @State searchQuery: string = '';
  @State searchResults: GcMessage[] = [];
  @State settingsOpen: boolean = false;
  @State editRoomTitle: string = '';
  @State editAnnouncement: string = '';
  @State inviteText: string = '';
  // tools
  @State caps: GcCapabilities | null = null;
  // settings
  @State editName: string = '';
  @State editServer: string = '';
  @State confirmAction: string = '';
  // media caches: userId/fileId -> local path
  @State avatarPaths: Record<string, string> = {};
  @State imagePaths: Record<string, string> = {};
  @State recording: boolean = false;
  @State playingKey: string = '';
  // preview overlay (ArkWeb only for HTML/PDF rendering)
  @State previewTitle: string = '';
  @State previewKindState: string = '';
  @State previewText: string = '';
  @State previewPath: string = '';
  private pollTimer: number = -1;
  private lastTypingSent: number = 0;
  private webController: webview.WebviewController = new webview.WebviewController();
  private listScroller: Scroller = new Scroller();
  private capturer: audio.AudioCapturer | null = null;
  private pcmChunks: Uint8Array[] = [];
  private player: media.AVPlayer | null = null;

  aboutToAppear(): void {
    // Chat/form pages: resize content instead of offsetting the page,
    // so the composer stays visible above the keyboard.
    this.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE);
    this.bootstrap();
  }

  aboutToDisappear(): void {
    if (this.pollTimer >= 0) {
      clearInterval(this.pollTimer);
    }
    ApiClient.shared.stopEvents();
    this.stopPlayer();
  }

  private privateRoom(): GcRoom | null {
    for (const room of this.rooms) {
      if (room.kind === 'private_agent') {
        return room;
      }
    }
    return null;
  }

  private groupRooms(): GcRoom[] {
    const filter = this.roomFilter.trim().toLowerCase();
    return this.rooms.filter((room: GcRoom) => room.kind !== 'private_agent' &&
      (filter.length === 0 || room.title.toLowerCase().indexOf(filter) >= 0));
  }

  private groupUnread(): number {
    let total = 0;
    for (const room of this.rooms) {
      if (room.kind !== 'private_agent') {
        total += room.unread;
      }
    }
    return total;
  }

  private showNotice(text: string): void {
    this.notice = text;
    setTimeout(() => {
      if (this.notice === text) {
        this.notice = '';
      }
    }, 3000);
  }

  async bootstrap(): Promise<void> {
    this.loading = true;
    this.serverUrl = ApiClient.shared.serverUrl;
    this.editServer = ApiClient.shared.serverUrl;
    if (ApiClient.shared.token.length > 0) {
      try {
        this.me = await ApiClient.shared.me();
        if (this.me !== null) {
          this.editName = this.me.display_name;
          await this.refreshRooms();
          this.startRealtime();
          const room = this.privateRoom();
          if (room !== null) {
            await this.openRoomById(room);
          }
        }
      } catch (e) {
        this.errorText = (e as Error).message;
      }
    }
    this.loading = false;
  }

  startRealtime(): void {
    ApiClient.shared.streamEvents('/api/events', 'user',
      (event: GcEvent) => { this.onUserEvent(event); },
      () => { this.refreshRooms(); });
    if (this.pollTimer < 0) {
      this.pollTimer = setInterval(() => {
        this.refreshRooms();
        if (this.openRoom !== null) {
          this.loadMessages(this.openRoom.id, false);
        }
      }, 15000);
    }
  }

  private onUserEvent(event: GcEvent): void {
    if (event.type === 'room_message' && event.message !== undefined) {
      if (this.openRoom !== null && event.message.room_id === this.openRoom.id) {
        this.upsertMessage(event.message);
        ApiClient.shared.markRead(this.openRoom.id, event.message.id);
      }
      this.refreshRooms();
    } else if (event.type === 'room_update' || event.type === 'member_left' ||
      event.type === 'announcement') {
      this.refreshRooms();
    }
  }

  private startRoomStream(roomId: number): void {
    ApiClient.shared.stopRoomEvents();
    ApiClient.shared.streamEvents(`/api/rooms/${roomId}/events`, `room-${roomId}`,
      (event: GcEvent) => { this.onRoomEvent(roomId, event); },
      () => {
        this.connected = true;
        if (this.openRoom !== null && this.openRoom.id === roomId) {
          this.loadMessages(roomId, false);
        }
        this.refreshRooms();
      });
  }

  private onRoomEvent(roomId: number, event: GcEvent): void {
    if (this.openRoom === null || this.openRoom.id !== roomId) {
      return;
    }
    if ((event.type === 'tool_hint' || event.type === 'file_edit') &&
      event.content !== undefined) {
      this.toolHint = event.content.substring(0, 120);
    } else if (event.type === 'message' && event.message !== undefined) {
      if (event.message.sender_name === 'daisy') {
        this.toolHint = '';
      }
      this.upsertMessage(event.message);
      ApiClient.shared.markRead(roomId, event.message.id);
      this.scrollToBottom();
    } else if ((event.type === 'recall' || event.type === 'reaction') &&
      event.message !== undefined) {
      this.upsertMessage(event.message);
    } else if (event.type === 'typing' && event.sender_name !== undefined) {
      const name = event.sender_name;
      if (this.me === null || name !== this.me.display_name) {
        if (this.typingNames.indexOf(name) < 0) {
          this.typingNames = this.typingNames.concat([name]);
        }
        setTimeout(() => {
          this.typingNames = this.typingNames.filter((n: string) => n !== name);
        }, 4000);
      }
    } else if (event.type === 'read' && event.user_id !== undefined &&
      event.message_id !== undefined && this.me !== null) {
      const reader = event.user_id;
      const upTo = event.message_id;
      if (reader !== this.me.id) {
        const meId = this.me.id;
        this.messages = this.messages.map((m: GcMessage) => {
          const readBy = m.read_by ?? [];
          if (m.sender_id === meId && m.id <= upTo && readBy.indexOf(reader) < 0) {
            const next: GcMessage = JSON.parse(JSON.stringify(m)) as GcMessage;
            next.read_by = readBy.concat([reader]);
            next.read_count = (m.read_count ?? 0) + 1;
            return next;
          }
          return m;
        });
      }
    } else if (event.type === 'announcement' || event.type === 'room_update' ||
      event.type === 'member_left') {
      this.refreshRooms();
    }
  }

  private upsertMessage(incoming: GcMessage): void {
    let index = -1;
    if (incoming.client_msg_id !== undefined && incoming.client_msg_id.length > 0) {
      index = this.messages.findIndex(
        (m: GcMessage) => m.client_msg_id === incoming.client_msg_id);
    }
    if (index < 0) {
      index = this.messages.findIndex((m: GcMessage) => m.id === incoming.id);
    }
    if (index >= 0) {
      const next = this.messages.slice();
      next[index] = incoming;
      this.messages = next;
    } else {
      this.messages = this.messages.concat([incoming])
        .sort((a: GcMessage, b: GcMessage) => a.id - b.id);
    }
    this.loadMessageImages([incoming]);
  }

  private scrollToBottom(): void {
    setTimeout(() => {
      if (this.messages.length > 0) {
        this.listScroller.scrollToIndex(this.messages.length - 1, false,
          ScrollAlign.END);
      }
    }, 60);
  }

  async refreshRooms(): Promise<void> {
    try {
      this.rooms = await ApiClient.shared.rooms();
      if (this.openRoom !== null) {
        const fresh = this.rooms.find(
          (r: GcRoom) => r.id === (this.openRoom as GcRoom).id);
        if (fresh !== undefined) {
          this.openRoom = fresh;
        }
      }
      this.loadAvatars();
    } catch (e) {
      this.errorText = (e as Error).message;
    }
  }

  private loadAvatars(): void {
    const wanted: number[] = [];
    if (this.me !== null && this.me.has_avatar === true) {
      wanted.push(this.me.id);
    }
    for (const room of this.rooms) {
      for (const member of room.members) {
        if (member.has_avatar === true && wanted.indexOf(member.id) < 0) {
          wanted.push(member.id);
        }
      }
    }
    for (const userId of wanted) {
      if (this.avatarPaths[`${userId}`] === undefined) {
        this.fetchAvatar(userId);
      }
    }
  }

  async fetchAvatar(userId: number): Promise<void> {
    try {
      const data = await ApiClient.shared.avatarBinary(userId);
      const path = ApiClient.shared.saveCache(`avatar-${userId}.img`, data);
      const next: Record<string, string> = JSON.parse(
        JSON.stringify(this.avatarPaths)) as Record<string, string>;
      next[`${userId}`] = path;
      this.avatarPaths = next;
    } catch (e) {
    }
  }

  private loadMessageImages(list: GcMessage[]): void {
    for (const msg of list) {
      if (msg.file !== undefined && previewKind(msg.file.name, msg.file.mime) === 'image' &&
        this.imagePaths[`${msg.file.id}`] === undefined) {
        this.fetchFileImage(msg.file.id, msg.file.name);
      }
    }
  }

  async fetchFileImage(fileId: number, name: string): Promise<void> {
    try {
      const data = await ApiClient.shared.fileBinary(fileId);
      const path = ApiClient.shared.saveCache(`file-${fileId}-${name}`, data);
      const next: Record<string, string> = JSON.parse(
        JSON.stringify(this.imagePaths)) as Record<string, string>;
      next[`${fileId}`] = path;
      this.imagePaths = next;
    } catch (e) {
    }
  }

  async doLogin(): Promise<void> {
    this.errorText = '';
    this.loading = true;
    try {
      ApiClient.shared.serverUrl = this.serverUrl.trim();
      await ApiClient.shared.saveSettings();
      if (this.registerMode) {
        this.me = await ApiClient.shared.register(this.username.trim(), this.password,
          this.displayName.trim().length > 0 ? this.displayName.trim() : this.username.trim());
      } else {
        this.me = await ApiClient.shared.login(this.username.trim(), this.password);
      }
      this.editName = this.me.display_name;
      this.editServer = ApiClient.shared.serverUrl;
      await this.refreshRooms();
      this.startRealtime();
      this.tab = 0;
      const room = this.privateRoom();
      if (room !== null) {
        await this.openRoomById(room);
      }
    } catch (e) {
      this.errorText = (e as Error).message;
    }
    this.loading = false;
  }

  async openRoomById(room: GcRoom): Promise<void> {
    this.openRoom = room;
    this.messages = [];
    this.replyTo = null;
    this.typingNames = [];
    this.toolHint = '';
    this.hasEarlier = false;
    await this.loadMessages(room.id, true);
    const last = this.messages.length > 0 ?
      this.messages[this.messages.length - 1].id : 0;
    ApiClient.shared.markRead(room.id, last);
    this.startRoomStream(room.id);
    this.scrollToBottom();
    this.refreshRooms();
  }

  async loadMessages(roomId: number, replace: boolean): Promise<void> {
    try {
      let after: number | undefined = undefined;
      if (!replace && this.messages.length > 0) {
        const positives = this.messages.filter((m: GcMessage) => m.id > 0);
        if (positives.length > 0) {
          after = positives[positives.length - 1].id;
        }
      }
      const fresh = await ApiClient.shared.messages(roomId, after);
      if (replace) {
        this.messages = fresh;
        this.hasEarlier = fresh.length >= 100;
        this.loadMessageImages(fresh);
      } else {
        for (const msg of fresh) {
          this.upsertMessage(msg);
        }
      }
    } catch (e) {
      this.errorText = (e as Error).message;
    }
  }

  async loadEarlier(): Promise<void> {
    const first = this.messages.find((m: GcMessage) => m.id > 0);
    if (first === undefined || this.openRoom === null) {
      return;
    }
    try {
      const list = await ApiClient.shared.messages(this.openRoom.id, undefined, first.id);
      this.hasEarlier = list.length >= 100;
      const known = new Set<number>(this.messages.map((m: GcMessage) => m.id));
      this.messages = list.filter((m: GcMessage) => !known.has(m.id))
        .concat(this.messages);
      this.loadMessageImages(list);
    } catch (e) {
      this.showNotice('加载更早消息失败');
    }
  }

  async doSend(): Promise<void> {
    const room = this.openRoom;
    const text = this.draft.trim();
    if (room === null || text.length === 0 || this.me === null) {
      return;
    }
    const clientMsgId = `${Date.now()}-${Math.random()}`;
    const reply = this.replyTo;
    const local: GcMessage = {
      id: -Date.now(), room_id: room.id, sender_id: this.me.id,
      sender_name: this.me.display_name, kind: 'text', content: text,
      created_at: Math.floor(Date.now() / 1000),
      reply_to: reply !== null ? {
        id: reply.id, sender_name: reply.sender_name,
        content: reply.content.substring(0, 120)
      } : undefined,
      reactions: [], mentions: [], client_msg_id: clientMsgId,
      read_by: [], read_count: 0, pending: true
    };
    this.messages = this.messages.concat([local]);
    this.draft = '';
    this.replyTo = null;
    this.scrollToBottom();
    await this.deliver(local);
  }

  async deliver(local: GcMessage): Promise<void> {
    try {
      const msg = await ApiClient.shared.send(local.room_id, local.content,
        local.client_msg_id ?? '', local.reply_to?.id ?? 0);
      this.upsertMessage(msg);
      this.refreshRooms();
    } catch (e) {
      const next: GcMessage = JSON.parse(JSON.stringify(local)) as GcMessage;
      next.pending = false;
      next.failed = true;
      this.upsertMessage(next);
    }
  }

  private onDraftChange(value: string): void {
    this.draft = value;
    const now = Date.now();
    if (value.length > 0 && this.openRoom !== null &&
      now - this.lastTypingSent > 2500) {
      this.lastTypingSent = now;
      ApiClient.shared.typing(this.openRoom.id);
    }
  }

  private mentionCandidates(): GcMember[] {
    const match = this.draft.match(/@([\w.-]*)$/);
    if (match === null || this.openRoom === null || this.me === null) {
      return [];
    }
    const query = match[1].toLowerCase();
    const meId = this.me.id;
    const people = this.openRoom.members.filter((m: GcMember) => m.id !== meId &&
      (m.username.toLowerCase().startsWith(query) ||
        m.display_name.toLowerCase().indexOf(query) >= 0));
    if ('daisy'.startsWith(query) &&
      people.findIndex((m: GcMember) => m.username === 'daisy') < 0) {
      people.unshift({
        id: 0, username: 'daisy', display_name: 'daisy', online: true
      });
    }
    return people.slice(0, 6);
  }

  private insertMention(username: string): void {
    this.draft = this.draft.replace(/@([\w.-]*)$/, `@${username} `);
  }

  async reactTo(msg: GcMessage, emoji: string): Promise<void> {
    this.menuFor = null;
    try {
      this.upsertMessage(await ApiClient.shared.react(msg.id, emoji));
    } catch (e) {
    }
  }

  async recallMsg(msg: GcMessage): Promise<void> {
    this.menuFor = null;
    try {
      this.upsertMessage(await ApiClient.shared.recall(msg.id));
      this.refreshRooms();
    } catch (e) {
      this.showNotice((e as Error).message);
    }
  }

  private copyText(text: string): void {
    const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
    pasteboard.getSystemPasteboard().setData(data).then(() => {
      this.showNotice('已复制');
    }).catch(() => {
      this.showNotice('复制失败');
    });
    this.menuFor = null;
  }

  /** Read a picker URI into bytes + display name. */
  private readUri(uri: string): ArrayBuffer {
    const stat = fileIo.statSync(uri);
    const file = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
    try {
      const buffer = new ArrayBuffer(stat.size);
      fileIo.readSync(file.fd, buffer);
      return buffer;
    } finally {
      fileIo.closeSync(file);
    }
  }

  private nameFromUri(uri: string): string {
    const decoded = decodeURIComponent(uri);
    const parts = decoded.split('/');
    const last = parts[parts.length - 1];
    return last.length > 0 ? last : 'file';
  }

  async pickAndUploadFiles(): Promise<void> {
    const room = this.openRoom;
    if (room === null) {
      return;
    }
    try {
      const context = getContext(this) as common.UIAbilityContext;
      const documentPicker = new picker.DocumentViewPicker(context);
      const options = new picker.DocumentSelectOptions();
      options.maxSelectNumber = 9;
      const uris = await documentPicker.select(options);
      for (const uri of uris) {
        const name = this.nameFromUri(uri);
        const data = this.readUri(uri);
        if (data.byteLength > 20 * 1024 * 1024) {
          this.showNotice(`${name} 太大了`);
          continue;
        }
        const msg = await ApiClient.shared.uploadFile(room.id, name,
          mimeForName(name), data);
        this.upsertMessage(msg);
      }
      this.scrollToBottom();
      this.refreshRooms();
    } catch (e) {
      this.showNotice('附件发送失败');
    }
  }

  async pickAndUploadPhotos(): Promise<void> {
    const room = this.openRoom;
    if (room === null) {
      return;
    }
    try {
      const photoPicker = new photoAccessHelper.PhotoViewPicker();
      const options = new photoAccessHelper.PhotoSelectOptions();
      options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
      options.maxSelectNumber = 9;
      const result = await photoPicker.select(options);
      for (const uri of result.photoUris) {
        let name = this.nameFromUri(uri);
        if (name.indexOf('.') < 0) {
          name = `${name}.jpg`;
        }
        const data = this.readUri(uri);
        const msg = await ApiClient.shared.uploadFile(room.id, name,
          mimeForName(name), data);
        this.upsertMessage(msg);
      }
      this.scrollToBottom();
      this.refreshRooms();
    } catch (e) {
      this.showNotice('图片发送失败');
    }
  }

  async pickAvatar(): Promise<void> {
    try {
      const photoPicker = new photoAccessHelper.PhotoViewPicker();
      const options = new photoAccessHelper.PhotoSelectOptions();
      options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
      options.maxSelectNumber = 1;
      const result = await photoPicker.select(options);
      if (result.photoUris.length === 0) {
        return;
      }
      const uri = result.photoUris[0];
      const data = this.readUri(uri);
      if (data.byteLength > 2 * 1024 * 1024) {
        this.showNotice('头像图片太大了（上限 2MB）');
        return;
      }
      this.me = await ApiClient.shared.uploadAvatar(data,
        mimeForName(this.nameFromUri(uri)));
      if (this.me !== null) {
        const next: Record<string, string> = {};
        for (const key of Object.keys(this.avatarPaths)) {
          if (key !== `${this.me.id}`) {
            next[key] = this.avatarPaths[key];
          }
        }
        this.avatarPaths = next;
        this.fetchAvatar(this.me.id);
        this.refreshRooms();
      }
      this.showNotice('头像已更新');
    } catch (e) {
      this.showNotice((e as Error).message);
    }
  }

  /** Voice message: native AudioCapturer PCM -> WAV upload (transcribed server-side). */
  async toggleRecording(): Promise<void> {
    if (this.recording) {
      await this.stopRecordingAndSend();
      return;
    }
    try {
      const context = getContext(this) as common.UIAbilityContext;
      const atManager = abilityAccessCtrl.createAtManager();
      const permissions: Permissions[] = ['ohos.permission.MICROPHONE'];
      const result = await atManager.requestPermissionsFromUser(context, permissions);
      if (result.authResults.length === 0 || result.authResults[0] !== 0) {
        this.showNotice('需要麦克风权限才能发语音');
        return;
      }
      const options: audio.AudioCapturerOptions = {
        streamInfo: {
          samplingRate: audio.AudioSamplingRate.SAMPLE_RATE_16000,
          channels: audio.AudioChannel.CHANNEL_1,
          sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE,
          encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW
        },
        capturerInfo: {
          source: audio.SourceType.SOURCE_TYPE_MIC,
          capturerFlags: 0
        }
      };
      this.capturer = await audio.createAudioCapturer(options);
      this.pcmChunks = [];
      this.capturer.on('readData', (data: ArrayBuffer) => {
        this.pcmChunks.push(new Uint8Array(data.slice(0)));
      });
      await this.capturer.start();
      this.recording = true;
    } catch (e) {
      this.showNotice('录音不可用');
      this.recording = false;
    }
  }

  async stopRecordingAndSend(): Promise<void> {
    const room = this.openRoom;
    this.recording = false;
    try {
      if (this.capturer !== null) {
        await this.capturer.stop();
        await this.capturer.release();
        this.capturer = null;
      }
    } catch (e) {
    }
    let total = 0;
    for (const chunk of this.pcmChunks) {
      total += chunk.length;
    }
    if (room === null || total === 0) {
      return;
    }
    const wav = this.wrapWav(total);
    try {
      const msg = await ApiClient.shared.uploadFile(room.id,
        `voice-${Date.now()}.wav`, 'audio/wav', wav);
      this.upsertMessage(msg);
      this.scrollToBottom();
      this.refreshRooms();
    } catch (e) {
      this.showNotice('语音发送失败');
    }
  }

  private wrapWav(pcmBytes: number): ArrayBuffer {
    const buffer = new ArrayBuffer(44 + pcmBytes);
    const view = new DataView(buffer);
    const writeAscii = (offset: number, text: string): void => {
      for (let i = 0; i < text.length; i++) {
        view.setUint8(offset + i, text.charCodeAt(i));
      }
    };
    writeAscii(0, 'RIFF');
    view.setUint32(4, 36 + pcmBytes, true);
    writeAscii(8, 'WAVE');
    writeAscii(12, 'fmt ');
    view.setUint32(16, 16, true);
    view.setUint16(20, 1, true);
    view.setUint16(22, 1, true);
    view.setUint32(24, 16000, true);
    view.setUint32(28, 32000, true);
    view.setUint16(32, 2, true);
    view.setUint16(34, 16, true);
    writeAscii(36, 'data');
    view.setUint32(40, pcmBytes, true);
    const out = new Uint8Array(buffer);
    let offset = 44;
    for (const chunk of this.pcmChunks) {
      out.set(chunk, offset);
      offset += chunk.length;
    }
    this.pcmChunks = [];
    return buffer;
  }

  async playAudio(key: string, path: string): Promise<void> {
    if (this.playingKey === key) {
      this.stopPlayer();
      return;
    }
    this.stopPlayer();
    try {
      this.player = await media.createAVPlayer();
      const player = this.player;
      player.on('stateChange', (state: string) => {
        if (state === 'prepared') {
          player.play();
        } else if (state === 'completed' || state === 'stopped' ||
          state === 'error') {
          this.playingKey = '';
        }
      });
      player.url = path;
      this.playingKey = key;
    } catch (e) {
      this.showNotice('播放失败');
      this.playingKey = '';
    }
  }

  private stopPlayer(): void {
    if (this.player !== null) {
      try {
        this.player.stop();
        this.player.release();
      } catch (e) {
      }
      this.player = null;
    }
    this.playingKey = '';
  }

  async playFileAudio(msg: GcMessage): Promise<void> {
    if (msg.file === undefined) {
      return;
    }
    const key = `file-${msg.file.id}`;
    let path = this.imagePaths[key];
    if (path === undefined) {
      try {
        const data = await ApiClient.shared.fileBinary(msg.file.id);
        path = ApiClient.shared.saveCache(`${key}-${msg.file.name}`, data);
        const next: Record<string, string> = JSON.parse(
          JSON.stringify(this.imagePaths)) as Record<string, string>;
        next[key] = path;
        this.imagePaths = next;
      } catch (e) {
        this.showNotice('语音加载失败');
        return;
      }
    }
    await this.playAudio(key, path);
  }

  async openPreview(name: string, mime: string, load: () => Promise<ArrayBuffer>): Promise<void> {
    try {
      const kind = previewKind(name, mime);
      const data = await load();
      this.previewTitle = name;
      this.previewKindState = kind;
      this.previewText = '';
      this.previewPath = '';
      if (kind === 'html') {
        this.previewText = ApiClient.shared.decodeText(data);
      } else if (kind === 'markdown' || kind === 'csv' || kind === 'code') {
        this.previewText = ApiClient.shared.decodeText(data)
          .substring(0, 60000);
      } else {
        this.previewPath = ApiClient.shared.saveCache(
          `preview-${Date.now()}-${name}`, data);
      }
    } catch (e) {
      this.showNotice('预览加载失败');
    }
  }

  async loadCaps(): Promise<void> {
    try {
      this.caps = await ApiClient.shared.capabilities();
    } catch (e) {
      this.errorText = (e as Error).message;
    }
  }

  async toggleCap(kind: string, id: string, enabled: boolean): Promise<void> {
    try {
      this.caps = await ApiClient.shared.setCapability(kind, id, enabled);
    } catch (e) {
      this.errorText = (e as Error).message;
      await this.loadCaps();
    }
  }

  async openDmPicker(): Promise<void> {
    this.dmOpen = true;
    try {
      this.dmUsers = await ApiClient.shared.users();
    } catch (e) {
      this.showNotice((e as Error).message);
    }
  }

  async startDm(user: GcUser): Promise<void> {
    try {
      const roomId = await ApiClient.shared.openDm(user.id);
      this.dmOpen = false;
      await this.refreshRooms();
      const room = this.rooms.find((r: GcRoom) => r.id === roomId);
      if (room !== undefined) {
        this.tab = 1;
        await this.openRoomById(room);
      }
    } catch (e) {
      this.showNotice((e as Error).message);
    }
  }

  async doSearch(): Promise<void> {
    if (this.openRoom === null || this.searchQuery.trim().length === 0) {
      return;
    }
    try {
      this.searchResults = await ApiClient.shared.search(
        this.openRoom.id, this.searchQuery.trim());
    } catch (e) {
      this.searchResults = [];
      this.showNotice('搜索失败');
    }
  }

  private jumpToMessage(id: number): void {
    this.searchOpen = false;
    const index = this.messages.findIndex((m: GcMessage) => m.id === id);
    if (index >= 0) {
      this.highlightId = id;
      this.listScroller.scrollToIndex(index, true, ScrollAlign.CENTER);
      setTimeout(() => {
        this.highlightId = 0;
      }, 1600);
    } else {
      this.showNotice('消息不在当前已加载范围，加载更早消息后再试');
    }
  }

  private openRoomSettings(): void {
    if (this.openRoom === null) {
      return;
    }
    this.editRoomTitle = this.openRoom.title;
    this.editAnnouncement = this.openRoom.announcement ?? '';
    this.inviteText = '';
    this.settingsOpen = true;
  }

  async createInvite(): Promise<void> {
    if (this.openRoom === null) {
      return;
    }
    try {
      const result = await ApiClient.shared.invite(this.openRoom.id);
      this.inviteText =
        `邀请你加入 daisy 群聊「${this.openRoom.title}」\n` +
        `${ApiClient.shared.serverUrl}\n邀请码：${result.code}` +
        `（${result.expires_in_days} 天内有效）`;
    } catch (e) {
      this.showNotice((e as Error).message);
    }
  }

  async runConfirmAction(): Promise<void> {
    const action = this.confirmAction;
    this.confirmAction = '';
    try {
      if (action === 'logout') {
        await ApiClient.shared.logout();
        ApiClient.shared.stopEvents();
        this.stopPlayer();
        this.me = null;
        this.rooms = [];
        this.openRoom = null;
        this.messages = [];
        this.caps = null;
      } else if (action === 'leave' && this.openRoom !== null) {
        await ApiClient.shared.leave(this.openRoom.id);
        this.settingsOpen = false;
        this.openRoom = null;
        this.messages = [];
        ApiClient.shared.stopRoomEvents();
        await this.refreshRooms();
      } else if (action.startsWith('kick:') && this.openRoom !== null) {
        await ApiClient.shared.kick(this.openRoom.id,
          parseInt(action.substring(5)));
        await this.refreshRooms();
      } else if (action.startsWith('transfer:') && this.openRoom !== null) {
        await ApiClient.shared.transfer(this.openRoom.id,
          parseInt(action.substring(9)));
        await this.refreshRooms();
        this.showNotice('群主已转让');
      }
    } catch (e) {
      this.showNotice((e as Error).message);
    }
  }

  @Builder
  loginPage() {
    Column({ space: 14 }) {
      DaisyMark({ markSize: 76 })
      Text('daisy').fontSize(30).fontWeight(FontWeight.Bold).fontColor(INK)
      Text('和 daisy 私聊、群聊，工具技能随手开关')
        .fontSize(14).fontColor(MUTED)
      TextInput({ placeholder: '服务器地址', text: this.serverUrl })
        .onChange((v: string) => { this.serverUrl = v; })
        .backgroundColor($r('app.color.card_bg')).borderRadius(12).height(48)
      TextInput({ placeholder: '用户名', text: this.username })
        .onChange((v: string) => { this.username = v; })
        .backgroundColor($r('app.color.card_bg')).borderRadius(12).height(48)
      if (this.registerMode) {
        TextInput({ placeholder: '显示名', text: this.displayName })
          .onChange((v: string) => { this.displayName = v; })
          .backgroundColor($r('app.color.card_bg')).borderRadius(12).height(48)
      }
      TextInput({ placeholder: '密码', text: this.password })
        .type(InputType.Password)
        .onChange((v: string) => { this.password = v; })
        .backgroundColor($r('app.color.card_bg')).borderRadius(12).height(48)
      Button(this.registerMode ? '注册并登录' : '登录')
        .width('100%').height(50).borderRadius(14)
        .backgroundColor(BLUE).fontColor($r('app.color.on_brand')).fontSize(16)
        .onClick(() => { this.doLogin(); })
      Button(this.registerMode ? '已有账号，去登录' : '没有账号，去注册')
        .backgroundColor(Color.Transparent).fontColor(BLUE)
        .onClick(() => { this.registerMode = !this.registerMode; })
      if (this.errorText.length > 0) {
        Text(this.errorText).fontSize(13).fontColor($r('app.color.danger'))
      }
    }
    .padding(24)
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(PAPER)
  }

  @Builder
  avatarView(userId: number, name: string, hasAvatar: boolean, size: number) {
    Stack() {
      if (name === 'daisy') {
        DaisyMark({ markSize: size })
      } else if (hasAvatar && this.avatarPaths[`${userId}`] !== undefined) {
        Image(this.avatarPaths[`${userId}`])
          .width(size).height(size).borderRadius(size / 2)
          .objectFit(ImageFit.Cover)
      } else {
        Circle({ width: size, height: size }).fill(BLUE_LIGHT)
        Text(name.length > 0 ? name.substring(0, 1) : '?')
          .fontSize(size * 0.42).fontColor($r('app.color.on_brand'))
          .fontWeight(FontWeight.Bold)
      }
    }
    .width(size).height(size)
  }

  @Builder
  fileBlock(msg: GcMessage) {
    if (msg.file !== undefined) {
      Column({ space: 6 }) {
        if (previewKind(msg.file.name, msg.file.mime) === 'image' &&
          this.imagePaths[`${msg.file.id}`] !== undefined) {
          Image(this.imagePaths[`${msg.file.id}`])
            .width('100%').height(220).borderRadius(12)
            .objectFit(ImageFit.Cover)
            .onClick(() => {
              const file = msg.file as GcFile;
              this.openPreview(file.name, file.mime,
                () => ApiClient.shared.fileBinary(file.id));
            })
        } else if (previewKind(msg.file.name, msg.file.mime) === 'audio') {
          Row({ space: 10 }) {
            Button(this.playingKey === `file-${msg.file.id}` ? '■' : '▶').accessibilityText('播放语音')
              .width(44).height(44).borderRadius(22)
              .backgroundColor(BLUE).fontColor($r('app.color.on_brand')).fontSize(16)
              .onClick(() => { this.playFileAudio(msg); })
            Column({ space: 2 }) {
              Text('语音消息').fontSize(14).fontColor(INK)
              Text(formatSize(msg.file.size)).fontSize(12).fontColor(MUTED)
            }.alignItems(HorizontalAlign.Start)
          }
        } else {
          Row({ space: 10 }) {
            Text('▤').fontSize(22).fontColor(BLUE)
            Column({ space: 2 }) {
              Text(msg.file.name).fontSize(14).fontColor(INK).maxLines(1)
              Text(`${previewKind(msg.file.name, msg.file.mime)} · ${formatSize(msg.file.size)}`)
                .fontSize(12).fontColor(MUTED)
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            Button('预览').fontSize(13).fontColor(BLUE)
              .backgroundColor($r('app.color.brand_tint')).borderRadius(10)
              .onClick(() => {
                const file = msg.file as GcFile;
                this.openPreview(file.name, file.mime,
                  () => ApiClient.shared.fileBinary(file.id));
              })
          }
        }
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
    }
  }

  @Builder
  messageBubble(msg: GcMessage, showDivider: boolean, isLastOwn: boolean) {
    Column({ space: 3 }) {
      if (showDivider) {
        Text(formatClock(msg.created_at)).fontSize(12).fontColor(MUTED)
          .width('100%').textAlign(TextAlign.Center)
          .margin({ top: 8, bottom: 4 })
      }
      Row({ space: 8 }) {
        if (this.me === null || msg.sender_id !== this.me.id) {
          this.avatarView(msg.sender_id, msg.sender_name,
            this.memberHasAvatar(msg.sender_id), 34)
        } else {
          Blank()
        }
        Column({ space: 3 }) {
          if (this.me === null || msg.sender_id !== this.me.id) {
            Text(msg.sender_name +
              (this.memberRole(msg.sender_id) === 'owner' ? ' · 群主' : ''))
              .fontSize(12).fontColor(MUTED)
          }
          Column({ space: 6 }) {
            if (msg.reply_to !== undefined && msg.recalled !== true) {
              Text(`${msg.reply_to.sender_name}：${msg.reply_to.content}`)
                .fontSize(12).fontColor(MUTED).maxLines(2)
                .padding(8).backgroundColor($r('app.color.quote_bg'))
                .borderRadius(8).width('100%')
                .onClick(() => {
                  this.jumpToMessage((msg.reply_to as GcReplyTo).id);
                })
            }
            if (msg.recalled === true) {
              Text('消息已撤回').fontSize(14).fontColor(MUTED)
                .fontStyle(FontStyle.Italic)
            } else {
              if (msg.file !== undefined) {
                this.fileBlock(msg)
              }
              if (displayText(msg.content).length > 0 &&
                !(msg.file !== undefined && msg.kind === 'file')) {
                Text(displayText(msg.content)).fontSize(15).fontColor(INK)
                  .lineHeight(22)
              }
              ForEach(previewLinks(msg.content), (link: PreviewLink) => {
                Row({ space: 8 }) {
                  Text('▤').fontSize(18).fontColor(BLUE)
                  Column({ space: 1 }) {
                    Text(link.name).fontSize(13).fontColor(BLUE).maxLines(1)
                    Text(previewKind(link.name, '')).fontSize(12).fontColor(MUTED)
                  }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                  Button('打开').fontSize(13).fontColor($r('app.color.on_brand'))
                    .backgroundColor(BLUE).borderRadius(10)
                    .onClick(() => {
                      this.openPreview(link.name, '',
                        () => ApiClient.shared.previewBinary(link.path));
                    })
                }
                .width('100%').padding(8)
                .backgroundColor($r('app.color.glass_soft')).borderRadius(10)
              })
            }
          }
          .alignItems(HorizontalAlign.Start)
          .padding(11)
          .backgroundColor(this.highlightId === msg.id ? $r('app.color.highlight_bg') :
            (this.me !== null && msg.sender_id === this.me.id ?
              $r('app.color.bubble_own') : $r('app.color.card_bg')))
          .borderRadius(16)
          .opacity(msg.pending === true ? 0.65 : 1)
          .gesture(LongPressGesture()
            .onAction(() => {
              if (msg.id > 0 && msg.recalled !== true) {
                this.menuFor = msg;
              }
            }))
          if (msg.reactions !== undefined && msg.reactions.length > 0) {
            Row({ space: 6 }) {
              ForEach(msg.reactions, (reaction: GcReaction) => {
                Button(`${reaction.emoji} ${reaction.count}`)
                  .fontSize(12).fontColor(INK)
                  .backgroundColor(this.me !== null &&
                    reaction.users.indexOf(this.me.id) >= 0 ?
                    $r('app.color.bubble_own') : $r('app.color.card_bg'))
                  .borderRadius(20).height(40)
                  .onClick(() => { this.reactTo(msg, reaction.emoji); })
              })
            }
          }
          if (isLastOwn && msg.pending !== true && msg.failed !== true && msg.id > 0) {
            Text((msg.read_count ?? 0) > 0 ?
              `${msg.read_count} 人已读` : '未读')
              .fontSize(12).fontColor(MUTED)
          }
          if (msg.failed === true) {
            Button('发送失败，点击重发').fontSize(12).fontColor($r('app.color.danger'))
              .backgroundColor(Color.Transparent)
              .onClick(() => {
                const next: GcMessage = JSON.parse(
                  JSON.stringify(msg)) as GcMessage;
                next.failed = false;
                next.pending = true;
                this.upsertMessage(next);
                this.deliver(next);
              })
          }
        }
        .alignItems(this.me !== null && msg.sender_id === this.me.id ?
          HorizontalAlign.End : HorizontalAlign.Start)
        .layoutWeight(1)
        if (this.me !== null && msg.sender_id === this.me.id) {
          this.avatarView(msg.sender_id, msg.sender_name,
            this.me.has_avatar === true, 34)
        }
      }
      .width('100%')
      .padding({ left: 10, right: 10, top: 3, bottom: 3 })
      .alignItems(VerticalAlign.Top)
    }
    .width('100%')
  }

  private memberHasAvatar(userId: number): boolean {
    if (this.openRoom === null) {
      return false;
    }
    const member = this.openRoom.members.find((m: GcMember) => m.id === userId);
    return member !== undefined && member.has_avatar === true;
  }

  private memberRole(userId: number): string {
    if (this.openRoom === null) {
      return '';
    }
    const member = this.openRoom.members.find((m: GcMember) => m.id === userId);
    return member?.role ?? '';
  }

  private roomSubtitle(room: GcRoom): string {
    if (!this.connected) {
      return '连接已断开，正在重连…';
    }
    if (room.kind === 'private_agent') {
      return '你的私人助手';
    }
    if (room.kind === 'group') {
      const online = room.members.filter((m: GcMember) => m.online === true).length;
      return `${room.members.length} 人 · ${online} 人在线`;
    }
    const other = room.members.find(
      (m: GcMember) => this.me === null || m.id !== this.me.id);
    return other !== undefined && other.online === true ? '在线' : '离线';
  }

  @Builder
  roomPage(room: GcRoom, isHome: boolean) {
    Column() {
      Row({ space: 6 }) {
        if (!isHome) {
          Button('‹').accessibilityText('返回').fontSize(26).backgroundColor(Color.Transparent)
            .fontColor(INK).width(40).height(40)
            .onClick(() => {
              this.openRoom = null;
              this.messages = [];
              ApiClient.shared.stopRoomEvents();
              this.refreshRooms();
            })
        }
        Column({ space: 1 }) {
          Text(room.title).fontSize(18).fontWeight(FontWeight.Bold)
            .fontColor(INK).maxLines(1)
          Text(this.roomSubtitle(room)).fontSize(12).fontColor(MUTED)
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        Button('⌕').accessibilityText('搜索消息').fontSize(20).backgroundColor(Color.Transparent)
          .fontColor(INK).width(40).height(40)
          .onClick(() => {
            this.searchOpen = true;
            this.searchResults = [];
          })
        Button('⋯').accessibilityText('聊天设置').fontSize(20).backgroundColor(Color.Transparent)
          .fontColor(INK).width(40).height(40)
          .onClick(() => { this.openRoomSettings(); })
      }
      .width('100%').padding({ left: 8, right: 8, top: 10, bottom: 6 })

      if (room.announcement !== undefined && room.announcement.length > 0) {
        Text(`公告：${room.announcement}`).fontSize(13).fontColor(INK)
          .width('100%').padding(10)
          .backgroundColor($r('app.color.announcement_bg'))
      }

      if (isHome && this.messages.length === 0) {
        Column({ space: 10 }) {
          DaisyMark({ markSize: 64 })
          Text(`你好，${this.me?.display_name ?? ''}`).fontSize(20)
            .fontWeight(FontWeight.Bold).fontColor(INK)
          Text('今天想完成什么？').fontSize(15).fontColor(MUTED)
          ForEach(['你能做什么？', '帮我做一个网页', '画一张图', '查一下今天的新闻'],
            (tip: string) => {
              Button(tip).backgroundColor($r('app.color.card_bg')).fontColor(INK)
                .borderRadius(14)
                .onClick(() => { this.draft = tip; })
            })
        }
        .width('100%').padding(20).alignItems(HorizontalAlign.Center)
      }

      if (this.hasEarlier) {
        Button('加载更早消息').fontSize(13).fontColor(BLUE)
          .backgroundColor(Color.Transparent)
          .onClick(() => { this.loadEarlier(); })
      }

      List({ scroller: this.listScroller }) {
        ForEach(this.messages, (msg: GcMessage, index: number) => {
          ListItem() {
            this.messageBubble(msg,
              index === 0 ||
                msg.created_at - this.messages[index - 1].created_at > 600,
              this.isLastOwn(index))
          }
        }, (msg: GcMessage) => `${msg.client_msg_id ?? msg.id}`)
      }
      .layoutWeight(1)
      .width('100%')
      .padding({ bottom: 76 })

      if (this.typingNames.length > 0) {
        Text((this.typingNames.length === 1 && this.typingNames[0] === 'daisy' ?
          'daisy 正在思考…' : `${this.typingNames.join('、')} 正在输入…`) +
          (this.toolHint.length > 0 ? ` ${this.toolHint}` : ''))
          .fontSize(12).fontColor(MUTED)
          .width('100%').padding({ left: 16, bottom: 4 })
      }
      if (this.notice.length > 0) {
        Text(this.notice).fontSize(12).fontColor(MUTED)
          .width('100%').textAlign(TextAlign.Center).padding(4)
      }

      if (this.mentionCandidates().length > 0) {
        Column() {
          ForEach(this.mentionCandidates(), (member: GcMember) => {
            Row({ space: 10 }) {
              this.avatarView(member.id, member.display_name,
                member.has_avatar === true, 30)
              Column({ space: 1 }) {
                Text(member.display_name).fontSize(14).fontColor(INK)
                Text(`@${member.username}`).fontSize(12).fontColor(MUTED)
              }.alignItems(HorizontalAlign.Start)
            }
            .width('100%').padding(10)
            .onClick(() => { this.insertMention(member.username); })
          })
        }
        .width('92%').backgroundColor(GLASS).borderRadius(16)
        .shadow({ radius: 14, color: $r('app.color.shadow'), offsetY: 3 })
        .margin({ bottom: 6 })
      }

      if (this.replyTo !== null) {
        Row({ space: 8 }) {
          Text(`回复 ${this.replyTo.sender_name}：${this.replyTo.content}`)
            .fontSize(12).fontColor(MUTED).maxLines(1).layoutWeight(1)
          Button('×').accessibilityText('关闭').fontSize(16).backgroundColor(Color.Transparent)
            .fontColor(MUTED)
            .onClick(() => { this.replyTo = null; })
        }
        .width('92%').padding(8)
        .backgroundColor($r('app.color.brand_tint')).borderRadius(12)
        .margin({ bottom: 6 })
      }

      Row({ space: 4 }) {
        Button('＋').accessibilityText('添加附件').fontSize(20).width(40).height(44)
          .backgroundColor(Color.Transparent).fontColor(BLUE)
          .onClick(() => { this.pickAndUploadFiles(); })
        Button('▣').accessibilityText('添加图片').fontSize(18).width(40).height(44)
          .backgroundColor(Color.Transparent).fontColor(BLUE)
          .onClick(() => { this.pickAndUploadPhotos(); })
        if (room.kind !== 'private_agent') {
          Button('@').accessibilityText('提及成员').fontSize(17).width(40).height(44)
            .backgroundColor(Color.Transparent).fontColor(BLUE)
            .onClick(() => {
              if (this.draft.indexOf('@daisy') < 0) {
                this.draft = `@daisy ${this.draft}`;
              }
            })
        }
        TextArea({ placeholder: '发消息，@daisy 唤起助手', text: this.draft })
          .onChange((v: string) => { this.onDraftChange(v); })
          .layoutWeight(1).height(46).borderRadius(23)
          .backgroundColor(Color.Transparent).fontSize(15)
        if (this.draft.trim().length > 0) {
          Button('发送').height(42).borderRadius(21)
            .backgroundColor(BLUE).fontColor($r('app.color.on_brand'))
            .onClick(() => { this.doSend(); })
        } else {
          Button(this.recording ? '■' : '🎙').accessibilityText(this.recording ? '停止录音' : '录制语音').width(46).height(46)
            .borderRadius(23)
            .backgroundColor(this.recording ? $r('app.color.danger') : BLUE)
            .fontColor($r('app.color.on_brand')).fontSize(17)
            .onClick(() => { this.toggleRecording(); })
        }
      }
      .width('94%')
      .padding(6)
      .backgroundColor(GLASS)
      .backgroundBlurStyle(BlurStyle.Thin)
      .borderRadius(28)
      .shadow({ radius: 16, color: $r('app.color.shadow'), offsetY: 4 })
      .margin({ bottom: 78 })
    }
    .width('100%').height('100%').backgroundColor(PAPER)
    .alignItems(HorizontalAlign.Center)
  }

  private isLastOwn(index: number): boolean {
    if (this.me === null || this.messages[index].sender_id !== this.me.id) {
      return false;
    }
    for (let i = index + 1; i < this.messages.length; i++) {
      if (this.messages[i].sender_id === this.me.id &&
        this.messages[i].failed !== true) {
        return false;
      }
    }
    return true;
  }

  @Builder
  groupsPage() {
    Column({ space: 10 }) {
      Row({ space: 10 }) {
        if (this.me !== null) {
          this.avatarView(this.me.id, this.me.display_name,
            this.me.has_avatar === true, 38)
        }
        Column({ space: 1 }) {
          Text('群聊').fontSize(22).fontWeight(FontWeight.Bold).fontColor(INK)
          Text(`${this.me?.display_name ?? ''} @${this.me?.username ?? ''}`)
            .fontSize(12).fontColor(MUTED)
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      }
      .width('100%').padding({ left: 16, right: 16, top: 14 })

      Row({ space: 8 }) {
        TextInput({ placeholder: '新群名称', text: this.newRoomTitle })
          .onChange((v: string) => { this.newRoomTitle = v; })
          .layoutWeight(1).height(44).borderRadius(12)
          .backgroundColor($r('app.color.card_bg'))
        Button('建群').backgroundColor(BLUE).fontColor($r('app.color.on_brand'))
          .borderRadius(12).height(44)
          .onClick(async () => {
            if (this.newRoomTitle.trim().length === 0) {
              return;
            }
            try {
              const roomId = await ApiClient.shared.createRoom(
                this.newRoomTitle.trim());
              this.newRoomTitle = '';
              await this.refreshRooms();
              const room = this.rooms.find((r: GcRoom) => r.id === roomId);
              if (room !== undefined) {
                await this.openRoomById(room);
              }
            } catch (e) {
              this.showNotice((e as Error).message);
            }
          })
      }.width('100%').padding({ left: 12, right: 12 })

      Row({ space: 8 }) {
        TextInput({ placeholder: '邀请码', text: this.joinCode })
          .onChange((v: string) => { this.joinCode = v; })
          .layoutWeight(1).height(44).borderRadius(12)
          .backgroundColor($r('app.color.card_bg'))
        Button('加入').backgroundColor(BLUE).fontColor($r('app.color.on_brand'))
          .borderRadius(12).height(44)
          .onClick(async () => {
            if (this.joinCode.trim().length === 0) {
              return;
            }
            try {
              const roomId = await ApiClient.shared.joinRoom(
                this.joinCode.trim());
              this.joinCode = '';
              await this.refreshRooms();
              const room = this.rooms.find((r: GcRoom) => r.id === roomId);
              if (room !== undefined) {
                await this.openRoomById(room);
              }
            } catch (e) {
              this.showNotice((e as Error).message);
            }
          })
        Button('悄悄话').backgroundColor($r('app.color.card_bg')).fontColor(BLUE)
          .borderRadius(12).height(44)
          .onClick(() => { this.openDmPicker(); })
      }.width('100%').padding({ left: 12, right: 12 })

      TextInput({ placeholder: '搜索聊天', text: this.roomFilter })
        .onChange((v: string) => { this.roomFilter = v; })
        .height(42).borderRadius(12).backgroundColor($r('app.color.card_bg'))
        .margin({ left: 12, right: 12 })

      if (this.groupRooms().length === 0) {
        Text('还没有群聊，建一个或用邀请码加入')
          .fontSize(14).fontColor(MUTED).padding(24)
      }

      List() {
        ForEach(this.groupRooms(), (room: GcRoom) => {
          ListItem() {
            Row({ space: 12 }) {
              Stack({ alignContent: Alignment.BottomEnd }) {
                if (room.kind === 'private_dm') {
                  this.avatarView(this.dmOther(room)?.id ?? 0,
                    this.dmOther(room)?.display_name ?? room.title,
                    this.dmOther(room)?.has_avatar === true, 46)
                  if (this.dmOther(room)?.online === true) {
                    Circle({ width: 12, height: 12 }).fill($r('app.color.online'))
                  }
                } else {
                  DaisyMark({ markSize: 46 })
                }
              }.width(46).height(46)
              Column({ space: 3 }) {
                Row() {
                  Text(room.title).fontSize(16)
                    .fontWeight(room.unread > 0 ?
                      FontWeight.Bold : FontWeight.Medium)
                    .fontColor(INK).maxLines(1).layoutWeight(1)
                  Text(room.last_at !== undefined && room.last_at > 0 ?
                    formatClock(room.last_at) : '')
                    .fontSize(12).fontColor(MUTED)
                }.width('100%')
                Row({ space: 8 }) {
                  Text((room.mentioned === true ? '[有人@我] ' : '') +
                    (room.kind === 'group' &&
                      room.last_sender !== undefined &&
                      room.last_sender.length > 0 ?
                      `${room.last_sender}：` : '') +
                    (room.last_msg ?? ''))
                    .fontSize(13)
                    .fontColor(room.mentioned === true ? BLUE : MUTED)
                    .maxLines(1).layoutWeight(1)
                  if (room.unread > 0) {
                    Text(room.unread > 99 ? '99+' : `${room.unread}`)
                      .fontSize(12).fontColor($r('app.color.on_brand'))
                      .backgroundColor(BLUE).borderRadius(10).padding(5)
                  }
                }.width('100%')
              }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            }
            .width('100%').padding(12).backgroundColor($r('app.color.card_bg'))
            .borderRadius(14)
            .margin({ left: 12, right: 12, top: 4, bottom: 4 })
            .onClick(() => { this.openRoomById(room); })
          }
        }, (room: GcRoom) => `${room.id}`)
      }.layoutWeight(1).width('100%').padding({ bottom: 84 })
    }
    .width('100%').height('100%').backgroundColor(PAPER)
  }

  private dmOther(room: GcRoom): GcMember | undefined {
    return room.members.find(
      (m: GcMember) => this.me === null || m.id !== this.me.id);
  }

  @Builder
  toolsPage() {
    Column({ space: 10 }) {
      Text('工具 / 技能').fontSize(22).fontWeight(FontWeight.Bold)
        .fontColor(INK).width('100%').padding({ left: 16, top: 14 })
      if (this.caps !== null) {
        Text(`模型：${this.caps.model}`).fontSize(14).fontColor(MUTED)
          .width('100%').padding({ left: 16 })
        if (this.caps.note !== undefined && this.caps.note.length > 0) {
          Text(this.caps.note).fontSize(12).fontColor(MUTED)
            .width('100%').padding({ left: 16, right: 16 })
        }
      }
      Button('刷新').backgroundColor(BLUE).fontColor($r('app.color.on_brand'))
        .borderRadius(12).margin({ left: 16 })
        .onClick(() => { this.loadCaps(); })
      Scroll() {
        Column({ space: 8 }) {
          if (this.caps !== null) {
            Text('工具').fontSize(16).fontWeight(FontWeight.Bold)
              .fontColor(INK).width('100%').padding({ left: 16, top: 8 })
            ForEach(this.caps.tools, (cap: GcCapability) => {
              Row() {
                Column({ space: 2 }) {
                  Text(cap.name).fontSize(15).fontColor(INK)
                  Text(cap.description ?? '').fontSize(12).fontColor(MUTED)
                }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                Toggle({ type: ToggleType.Switch, isOn: cap.enabled })
                  .onChange((on: boolean) => {
                    this.toggleCap('tool', cap.id, on);
                  })
              }
              .width('100%').padding(12).backgroundColor($r('app.color.card_bg'))
              .borderRadius(14)
            })
            Text('技能').fontSize(16).fontWeight(FontWeight.Bold)
              .fontColor(INK).width('100%').padding({ left: 16, top: 8 })
            ForEach(this.caps.skills, (cap: GcCapability) => {
              Row() {
                Column({ space: 2 }) {
                  Text(cap.name).fontSize(15).fontColor(INK)
                  Text(cap.description ?? '').fontSize(12).fontColor(MUTED)
                }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                Toggle({ type: ToggleType.Switch, isOn: cap.enabled })
                  .onChange((on: boolean) => {
                    this.toggleCap('skill', cap.id, on);
                  })
              }
              .width('100%').padding(12).backgroundColor($r('app.color.card_bg'))
              .borderRadius(14)
            })
          }
        }
        .padding({ left: 12, right: 12, bottom: 96 })
      }.layoutWeight(1).width('100%')
    }
    .width('100%').height('100%').backgroundColor(PAPER)
    .onAppear(() => {
      if (this.caps === null) {
        this.loadCaps();
      }
    })
  }

  @Builder
  settingsPage() {
    Scroll() {
      Column({ space: 14 }) {
        Text('设置').fontSize(22).fontWeight(FontWeight.Bold).fontColor(INK)
          .width('100%')
        if (this.me !== null) {
          this.avatarView(this.me.id, this.me.display_name,
            this.me.has_avatar === true, 84)
        }
        Button('更换头像').backgroundColor($r('app.color.card_bg')).fontColor(BLUE)
          .borderRadius(12)
          .onClick(() => { this.pickAvatar(); })
        Text(this.me?.display_name ?? '').fontSize(18)
          .fontWeight(FontWeight.Bold).fontColor(INK)
        Text(`@${this.me?.username ?? ''}`).fontSize(13).fontColor(MUTED)
        TextInput({ placeholder: '显示名', text: this.editName })
          .onChange((v: string) => { this.editName = v; })
          .width('100%').height(48).borderRadius(12)
          .backgroundColor($r('app.color.card_bg'))
        Button('保存姓名').width('100%').height(48).borderRadius(14)
          .backgroundColor(BLUE).fontColor($r('app.color.on_brand'))
          .onClick(async () => {
            try {
              this.me = await ApiClient.shared.updateProfile(
                this.editName.trim());
              this.showNotice('已保存');
              this.refreshRooms();
            } catch (e) {
              this.showNotice((e as Error).message);
            }
          })
        TextInput({ placeholder: '服务器地址', text: this.editServer })
          .onChange((v: string) => { this.editServer = v; })
          .width('100%').height(48).borderRadius(12)
          .backgroundColor($r('app.color.card_bg'))
        Button('保存服务器（需重新登录）').width('100%').height(48)
          .borderRadius(14).backgroundColor($r('app.color.card_bg')).fontColor(BLUE)
          .onClick(async () => {
            ApiClient.shared.serverUrl = this.editServer.trim();
            await ApiClient.shared.saveSettings();
            this.confirmAction = 'logout';
          })
        Button('退出登录').width('100%').height(48).borderRadius(14)
          .backgroundColor($r('app.color.card_bg')).fontColor($r('app.color.danger'))
          .onClick(() => { this.confirmAction = 'logout'; })
        if (this.notice.length > 0) {
          Text(this.notice).fontSize(13).fontColor(MUTED)
        }
        if (this.errorText.length > 0) {
          Text(this.errorText).fontSize(13).fontColor($r('app.color.danger'))
        }
      }
      .padding(20)
      .width('100%')
      .alignItems(HorizontalAlign.Center)
    }
    .width('100%').height('100%').backgroundColor(PAPER)
    .padding({ bottom: 84 })
  }

  @Builder
  sheetShell(title: string, close: () => void) {
    Row() {
      Text(title).fontSize(18).fontWeight(FontWeight.Bold).fontColor(INK)
        .layoutWeight(1)
      Button('×').accessibilityText('关闭').fontSize(22).backgroundColor(Color.Transparent)
        .fontColor(MUTED).width(40).height(40)
        .onClick(close)
    }
    .width('100%').padding({ left: 16, right: 8, top: 12, bottom: 6 })
  }

  @Builder
  dmSheet() {
    Column({ space: 8 }) {
      this.sheetShell('悄悄话', () => { this.dmOpen = false; })
      TextInput({ placeholder: '搜索用户', text: this.dmFilter })
        .onChange((v: string) => { this.dmFilter = v; })
        .height(44).borderRadius(12).backgroundColor(PAPER)
        .margin({ left: 14, right: 14 })
      List() {
        ForEach(this.dmUsers.filter((u: GcUser) =>
          this.dmFilter.trim().length === 0 ||
          u.display_name.toLowerCase().indexOf(
            this.dmFilter.trim().toLowerCase()) >= 0 ||
          u.username.toLowerCase().indexOf(
            this.dmFilter.trim().toLowerCase()) >= 0), (user: GcUser) => {
          ListItem() {
            Row({ space: 12 }) {
              this.avatarView(user.id, user.display_name,
                user.has_avatar === true, 42)
              Column({ space: 2 }) {
                Text(user.display_name).fontSize(15).fontColor(INK)
                Text(`@${user.username}`).fontSize(12).fontColor(MUTED)
              }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            }
            .width('100%').padding(12)
            .onClick(() => { this.startDm(user); })
          }
        }, (user: GcUser) => `${user.id}`)
      }.layoutWeight(1).width('100%')
    }
    .width('100%').height('78%')
    .backgroundColor($r('app.color.card_bg')).borderRadius(24)
  }

  @Builder
  searchSheet() {
    Column({ space: 8 }) {
      this.sheetShell('搜索消息', () => { this.searchOpen = false; })
      Row({ space: 8 }) {
        TextInput({ placeholder: '关键词', text: this.searchQuery })
          .onChange((v: string) => { this.searchQuery = v; })
          .onSubmit(() => { this.doSearch(); })
          .layoutWeight(1).height(44).borderRadius(12)
          .backgroundColor(PAPER)
        Button('搜索').backgroundColor(BLUE).fontColor($r('app.color.on_brand'))
          .borderRadius(12).height(44)
          .onClick(() => { this.doSearch(); })
      }.width('100%').padding({ left: 14, right: 14 })
      List() {
        ForEach(this.searchResults, (msg: GcMessage) => {
          ListItem() {
            Column({ space: 3 }) {
              Row() {
                Text(msg.sender_name).fontSize(13).fontColor(BLUE)
                  .layoutWeight(1)
                Text(formatClock(msg.created_at)).fontSize(12)
                  .fontColor(MUTED)
              }.width('100%')
              Text(displayText(msg.content)).fontSize(14).fontColor(INK)
                .maxLines(3)
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%').padding(12)
            .onClick(() => { this.jumpToMessage(msg.id); })
          }
        }, (msg: GcMessage) => `${msg.id}`)
      }.layoutWeight(1).width('100%')
    }
    .width('100%').height('78%')
    .backgroundColor($r('app.color.card_bg')).borderRadius(24)
  }

  @Builder
  roomSettingsSheet() {
    Scroll() {
      Column({ space: 10 }) {
        this.sheetShell('群设置', () => { this.settingsOpen = false; })
        if (this.openRoom !== null && this.openRoom.kind === 'group') {
          TextInput({ placeholder: '群名称', text: this.editRoomTitle })
            .onChange((v: string) => { this.editRoomTitle = v; })
            .height(46).borderRadius(12).backgroundColor(PAPER)
            .margin({ left: 14, right: 14 })
          Button('保存群名').backgroundColor(BLUE).fontColor($r('app.color.on_brand'))
            .borderRadius(12).margin({ left: 14 })
            .onClick(async () => {
              if (this.openRoom === null) {
                return;
              }
              try {
                await ApiClient.shared.renameRoom(this.openRoom.id,
                  this.editRoomTitle.trim());
                await this.refreshRooms();
                this.showNotice('群名已保存');
              } catch (e) {
                this.showNotice((e as Error).message);
              }
            })
          TextArea({ placeholder: '群公告', text: this.editAnnouncement })
            .onChange((v: string) => { this.editAnnouncement = v; })
            .height(84).borderRadius(12).backgroundColor(PAPER)
            .margin({ left: 14, right: 14 })
          Button('保存公告').backgroundColor(BLUE).fontColor($r('app.color.on_brand'))
            .borderRadius(12).margin({ left: 14 })
            .onClick(async () => {
              if (this.openRoom === null) {
                return;
              }
              try {
                await ApiClient.shared.setAnnouncement(this.openRoom.id,
                  this.editAnnouncement.trim());
                await this.refreshRooms();
                this.showNotice('公告已保存');
              } catch (e) {
                this.showNotice((e as Error).message);
              }
            })
          Button('生成邀请码').backgroundColor($r('app.color.card_bg')).fontColor(BLUE)
            .borderRadius(12).margin({ left: 14 })
            .onClick(() => { this.createInvite(); })
          if (this.inviteText.length > 0) {
            Text(this.inviteText).fontSize(13).fontColor(INK)
              .padding(12).backgroundColor(PAPER).borderRadius(12)
              .margin({ left: 14, right: 14 })
              .onClick(() => { this.copyText(this.inviteText); })
            Text('点上面复制邀请文本').fontSize(12).fontColor(MUTED)
              .margin({ left: 14 })
          }
        }
        Text('成员').fontSize(16).fontWeight(FontWeight.Bold).fontColor(INK)
          .width('100%').padding({ left: 16, top: 8 })
        if (this.openRoom !== null) {
          ForEach(this.openRoom.members, (member: GcMember) => {
            Row({ space: 10 }) {
              Stack({ alignContent: Alignment.BottomEnd }) {
                this.avatarView(member.id, member.display_name,
                  member.has_avatar === true, 40)
                if (member.online === true) {
                  Circle({ width: 11, height: 11 }).fill($r('app.color.online'))
                }
              }.width(40).height(40)
              Column({ space: 2 }) {
                Text(member.display_name +
                  (member.role === 'owner' ? ' · 群主' : ''))
                  .fontSize(15).fontColor(INK)
                Text(`@${member.username} · ${member.online === true ? '在线' : '离线'}`)
                  .fontSize(12).fontColor(MUTED)
              }.alignItems(HorizontalAlign.Start).layoutWeight(1)
              if (this.openRoom !== null &&
                this.openRoom.kind === 'group' &&
                this.openRoom.my_role === 'owner' &&
                this.me !== null && member.id !== this.me.id) {
                Button('转让').fontSize(12).fontColor(BLUE).height(40)
                  .backgroundColor($r('app.color.brand_tint')).borderRadius(10)
                  .onClick(() => {
                    this.confirmAction = `transfer:${member.id}`;
                  })
                Button('移出').fontSize(12).fontColor($r('app.color.danger')).height(40)
                  .backgroundColor($r('app.color.danger_bg')).borderRadius(10)
                  .onClick(() => {
                    this.confirmAction = `kick:${member.id}`;
                  })
              }
            }
            .width('100%').padding({ left: 14, right: 14, top: 6, bottom: 6 })
          }, (member: GcMember) => `${member.id}`)
        }
        if (this.openRoom !== null && this.openRoom.kind !== 'private_agent') {
          Button(this.openRoom.kind === 'group' ? '退出群聊' : '退出悄悄话')
            .width('92%').height(48).borderRadius(14)
            .backgroundColor($r('app.color.danger_bg')).fontColor($r('app.color.danger'))
            .margin({ top: 14, bottom: 24 })
            .onClick(() => { this.confirmAction = 'leave'; })
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%').height('86%')
    .backgroundColor($r('app.color.card_bg')).borderRadius(24)
  }

  @Builder
  messageMenuSheet() {
    Column({ space: 6 }) {
      Row({ space: 8 }) {
        ForEach(REACTION_EMOJIS, (emoji: string) => {
          Button(emoji).fontSize(20).width(46).height(46).borderRadius(23)
            .backgroundColor(PAPER)
            .onClick(() => {
              if (this.menuFor !== null) {
                this.reactTo(this.menuFor, emoji);
              }
            })
        })
      }.width('100%').justifyContent(FlexAlign.Center).padding({ top: 14 })
      Button('引用回复').width('92%').height(48).borderRadius(14)
        .backgroundColor(PAPER).fontColor(INK)
        .onClick(() => {
          this.replyTo = this.menuFor;
          this.menuFor = null;
        })
      Button('复制').width('92%').height(48).borderRadius(14)
        .backgroundColor(PAPER).fontColor(INK)
        .onClick(() => {
          if (this.menuFor !== null) {
            this.copyText(this.menuFor.content);
          }
        })
      if (this.menuFor !== null && this.me !== null &&
        this.menuFor.sender_id === this.me.id &&
        Date.now() / 1000 - this.menuFor.created_at < 120) {
        Button('撤回').width('92%').height(48).borderRadius(14)
          .backgroundColor($r('app.color.danger_bg')).fontColor($r('app.color.danger'))
          .onClick(() => {
            if (this.menuFor !== null) {
              this.recallMsg(this.menuFor);
            }
          })
      }
      Button('取消').width('92%').height(48).borderRadius(14)
        .backgroundColor(Color.Transparent).fontColor(MUTED)
        .margin({ bottom: 18 })
        .onClick(() => { this.menuFor = null; })
    }
    .width('100%')
    .backgroundColor($r('app.color.card_bg')).borderRadius(24)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  confirmSheet() {
    Column({ space: 14 }) {
      Text(this.confirmText()).fontSize(17)
        .fontWeight(FontWeight.Bold).fontColor(INK)
        .padding({ top: 20, left: 20, right: 20 })
      Row({ space: 10 }) {
        Button('取消').layoutWeight(1).height(48).borderRadius(14)
          .backgroundColor(PAPER).fontColor(INK)
          .onClick(() => { this.confirmAction = ''; })
        Button('确认').layoutWeight(1).height(48).borderRadius(14)
          .backgroundColor($r('app.color.danger')).fontColor($r('app.color.on_brand'))
          .onClick(() => { this.runConfirmAction(); })
      }
      .width('100%').padding({ left: 16, right: 16, bottom: 20 })
    }
    .width('92%').backgroundColor($r('app.color.card_bg')).borderRadius(24)
    .alignItems(HorizontalAlign.Center)
  }

  private confirmText(): string {
    if (this.confirmAction === 'logout') {
      return '退出登录？';
    }
    if (this.confirmAction === 'leave') {
      return '退出这个聊天？';
    }
    if (this.confirmAction.startsWith('kick:')) {
      return '把这个成员移出群聊？';
    }
    if (this.confirmAction.startsWith('transfer:')) {
      return '把群主转让给这个成员？';
    }
    return '确认？';
  }

  @Builder
  previewPage() {
    Column() {
      Row() {
        Button('‹').accessibilityText('返回').fontSize(26).backgroundColor(Color.Transparent)
          .fontColor(INK).width(40).height(40)
          .onClick(() => {
            this.stopPlayer();
            this.previewKindState = '';
            this.previewTitle = '';
            this.previewText = '';
            this.previewPath = '';
          })
        Text(this.previewTitle).fontSize(16).fontColor(INK).maxLines(1)
          .layoutWeight(1)
        Text(this.previewKindState).fontSize(12).fontColor(MUTED)
      }.width('100%').padding(10)
      if (this.previewKindState === 'html') {
        Web({ src: 'about:blank', controller: this.webController })
          .layoutWeight(1).width('100%')
          .onControllerAttached(() => {
            this.webController.loadData(this.previewText, 'text/html',
              'utf-8', '', '');
          })
      } else if (this.previewKindState === 'image') {
        Image(this.previewPath).layoutWeight(1).width('100%')
          .objectFit(ImageFit.Contain)
      } else if (this.previewKindState === 'video') {
        Video({ src: this.previewPath })
          .layoutWeight(1).width('100%')
          .controls(true).autoPlay(false)
      } else if (this.previewKindState === 'audio') {
        Column({ space: 16 }) {
          Text('🎙').fontSize(56)
          Button(this.playingKey === 'preview' ? '停止' : '播放')
            .width(140).height(50).borderRadius(25)
            .backgroundColor(BLUE).fontColor($r('app.color.on_brand'))
            .onClick(() => {
              this.playAudio('preview', this.previewPath);
            })
        }
        .layoutWeight(1).width('100%')
        .justifyContent(FlexAlign.Center)
      } else if (this.previewKindState === 'pdf') {
        Web({ src: `file://${this.previewPath}`, controller: this.webController })
          .layoutWeight(1).width('100%')
      } else if (this.previewKindState === 'markdown') {
        Scroll() {
          Column({ space: 6 }) {
            ForEach(this.previewText.split('\n'), (line: string, index: number) => {
              Text(this.markdownLine(line))
                .fontSize(line.startsWith('# ') ? 24 :
                  line.startsWith('## ') ? 20 : 15)
                .fontWeight(line.startsWith('#') ?
                  FontWeight.Bold : FontWeight.Normal)
                .fontColor(INK).lineHeight(24).width('100%')
            }, (line: string, index: number) => `${index}`)
          }
          .padding(18).width('100%').alignItems(HorizontalAlign.Start)
        }.layoutWeight(1).width('100%')
      } else if (this.previewKindState === 'csv') {
        Scroll() {
          Column({ space: 4 }) {
            ForEach(this.previewText.split('\n'), (line: string, index: number) => {
              Text(line.split(',').join('  |  '))
                .fontSize(13).fontColor(INK)
                .fontFamily('monospace').width('100%')
                .backgroundColor(index === 0 ? $r('app.color.brand_tint') : Color.Transparent)
                .padding(6).borderRadius(6)
            }, (line: string, index: number) => `${index}`)
          }
          .padding(14).width('100%').alignItems(HorizontalAlign.Start)
        }.layoutWeight(1).width('100%')
      } else {
        Scroll() {
          Text(this.previewText.length > 0 ? this.previewText :
            `已保存到本地缓存：${this.previewPath}`)
            .fontSize(13).fontColor(INK).fontFamily('monospace')
            .lineHeight(20).padding(16).width('100%')
        }.layoutWeight(1).width('100%')
      }
    }
    .width('100%').height('100%').backgroundColor($r('app.color.card_bg'))
  }

  private markdownLine(line: string): string {
    return line.replace(/^#{1,6}\s+/, '')
      .replace(/\*\*([^*]+)\*\*/g, '$1')
      .replace(/`([^`]+)`/g, '$1');
  }

  @Builder
  tabBar() {
    Row() {
      ForEach([0, 1, 2, 3], (idx: number) => {
        Stack({ alignContent: Alignment.TopEnd }) {
          Column() {
            TabIcon({ kind: idx, active: this.tab === idx })
          }
          .width('100%').padding({ top: 8, bottom: 8 })
          .backgroundColor(this.tab === idx ? $r('app.color.brand_tint') : Color.Transparent)
          .borderRadius(22)
          if (idx === 1 && this.groupUnread() > 0) {
            Text(this.groupUnread() > 99 ? '99+' : `${this.groupUnread()}`)
              .fontSize(12).fontColor($r('app.color.on_brand')).backgroundColor(BLUE)
              .borderRadius(9).padding(4)
          }
        }
        .layoutWeight(1)
        .accessibilityText(['私聊', '群聊', '工具技能', '设置'][idx])
        .accessibilityLevel('yes')
        .onClick(() => {
          this.tab = idx;
          if (idx === 0) {
            const room = this.privateRoom();
            if (room !== null &&
              (this.openRoom === null || this.openRoom.id !== room.id)) {
              this.openRoomById(room);
            }
          }
        })
      })
    }
    .width('92%')
    .padding(6)
    .backgroundColor(GLASS)
    .backgroundBlurStyle(BlurStyle.Thin)
    .borderRadius(28)
    .shadow({ radius: 16, color: $r('app.color.shadow'), offsetY: 4 })
    .margin({ bottom: 12 })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (this.loading && this.me === null) {
        Column({ space: 14 }) {
          DaisyMark({ markSize: 64 })
          LoadingProgress().width(36).height(36).color(BLUE)
        }
        .width('100%').height('100%')
        .justifyContent(FlexAlign.Center).backgroundColor(PAPER)
      } else if (this.me === null) {
        this.loginPage()
      } else if (this.previewKindState.length > 0) {
        this.previewPage()
      } else if (this.tab === 0) {
        if (this.openRoom !== null && this.openRoom.kind === 'private_agent') {
          this.roomPage(this.openRoom, true)
        } else {
          Column({ space: 12 }) {
            DaisyMark({ markSize: 72 })
            Text(`你好，${this.me.display_name}`).fontSize(20)
              .fontWeight(FontWeight.Bold).fontColor(INK)
            Button('开始私聊').backgroundColor(BLUE).fontColor($r('app.color.on_brand'))
              .borderRadius(14)
              .onClick(async () => {
                await this.refreshRooms();
                const room = this.privateRoom();
                if (room !== null) {
                  this.openRoomById(room);
                }
              })
          }
          .width('100%').height('100%')
          .justifyContent(FlexAlign.Center).backgroundColor(PAPER)
          .onAppear(async () => {
            const room = this.privateRoom();
            if (room !== null &&
              (this.openRoom === null ||
                this.openRoom.kind !== 'private_agent')) {
              this.openRoomById(room);
            }
          })
        }
      } else if (this.tab === 1 && this.openRoom !== null &&
        this.openRoom.kind !== 'private_agent') {
        this.roomPage(this.openRoom, false)
      } else if (this.tab === 1) {
        this.groupsPage()
      } else if (this.tab === 2) {
        this.toolsPage()
      } else {
        this.settingsPage()
      }

      if (this.me !== null && this.previewKindState.length === 0) {
        this.tabBar()
      }

      if (this.dmOpen || this.searchOpen || this.settingsOpen ||
        this.menuFor !== null || this.confirmAction.length > 0) {
        Column() {
          Blank()
          if (this.dmOpen) {
            this.dmSheet()
          } else if (this.searchOpen) {
            this.searchSheet()
          } else if (this.settingsOpen) {
            this.roomSettingsSheet()
          } else if (this.menuFor !== null) {
            this.messageMenuSheet()
          } else {
            this.confirmSheet()
            Blank().height(24)
          }
        }
        .width('100%').height('100%')
        .backgroundColor($r('app.color.scrim'))
        .alignItems(HorizontalAlign.Center)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(PAPER)
    // Immersive: page background drawing extends under the status bar
    // and navigation bar; interactive content stays in the safe area.
    .expandSafeArea([SafeAreaType.SYSTEM],
      [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
