import { webview } from '@kit.ArkWeb';
import { ApiClient } from '../common/ApiClient';
import {
  displayText, GcCapabilities, GcMessage, GcRoom, GcUser, previewLinks
} from '../common/Models';

const BLUE = '#1A5FAF';
const BLUE_LIGHT = '#57B3EE';
const YELLOW = '#F5C22F';
const INK = '#1B2430';
const MUTED = '#6B7686';
const PAPER = '#F6F8FB';

/** Drawn daisy flower mark: blue petals, yellow core. No text icons. */
@Component
struct DaisyMark {
  @Prop size: number = 28;

  build() {
    Stack() {
      ForEach([0, 60, 120, 180, 240, 300], (deg: number) => {
        Circle({ width: this.size * 0.42, height: this.size * 0.42 })
          .fill(BLUE_LIGHT)
          .offset({
            x: Math.cos(deg * Math.PI / 180) * this.size * 0.28,
            y: Math.sin(deg * Math.PI / 180) * this.size * 0.28
          })
      })
      Circle({ width: this.size * 0.4, height: this.size * 0.4 }).fill(YELLOW)
    }
    .width(this.size)
    .height(this.size)
  }
}

/** Drawn tab icons (shapes only): bubbles / wrench / gear. */
@Component
struct TabIcon {
  @Prop kind: number = 1;
  @Prop active: boolean = false;

  build() {
    if (this.kind === 0) {
      DaisyMark({ size: 28 }).opacity(this.active ? 1 : 0.45)
    } else if (this.kind === 1) {
      Stack() {
        Rect({ width: 20, height: 15 }).fill(this.active ? BLUE : MUTED)
          .borderRadius(6).offset({ x: -4, y: -3 })
        Rect({ width: 17, height: 13 }).fill(this.active ? BLUE_LIGHT : '#B9C2CF')
          .borderRadius(6).offset({ x: 5, y: 5 })
      }.width(28).height(28)
    } else if (this.kind === 2) {
      Stack() {
        Rect({ width: 6, height: 20 }).fill(this.active ? BLUE : MUTED)
          .borderRadius(3).rotate({ angle: 40 })
        Circle({ width: 11, height: 11 }).fill(this.active ? BLUE : MUTED)
          .offset({ x: 7, y: -8 })
        Circle({ width: 5, height: 5 }).fill('#FFFFFF').offset({ x: 7, y: -8 })
      }.width(28).height(28)
    } else {
      Stack() {
        ForEach([0, 45, 90, 135], (deg: number) => {
          Rect({ width: 6, height: 24 }).fill(this.active ? BLUE : MUTED)
            .borderRadius(3).rotate({ angle: deg })
        })
        Circle({ width: 15, height: 15 }).fill(this.active ? BLUE : MUTED)
        Circle({ width: 7, height: 7 }).fill('#FFFFFF')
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
  @State sending: boolean = false;
  // groups
  @State newRoomTitle: string = '';
  @State joinCode: string = '';
  // tools
  @State caps: GcCapabilities | null = null;
  // settings
  @State editName: string = '';
  // preview (ArkWeb only here)
  @State previewTitle: string = '';
  @State previewHtml: string = '';
  private pollTimer: number = -1;
  private webController: webview.WebviewController = new webview.WebviewController();

  aboutToAppear(): void {
    this.bootstrap();
  }

  aboutToDisappear(): void {
    if (this.pollTimer >= 0) {
      clearInterval(this.pollTimer);
    }
    ApiClient.shared.stopEvents();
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
    return this.rooms.filter((room: GcRoom) => room.kind !== 'private_agent');
  }

  private groupUnread(): number {
    let total = 0;
    for (const room of this.groupRooms()) {
      total += room.unread;
    }
    return total;
  }

  async bootstrap(): Promise<void> {
    this.loading = true;
    if (ApiClient.shared.token.length > 0) {
      try {
        this.me = await ApiClient.shared.me();
        if (this.me !== null) {
          this.editName = this.me.display_name;
          await this.refreshRooms();
          this.startRealtime();
        }
      } catch (e) {
        this.errorText = (e as Error).message;
      }
    }
    this.loading = false;
  }

  startRealtime(): void {
    ApiClient.shared.streamEvents((_event: Record<string, Object>) => {
      this.refreshRooms();
      if (this.openRoom !== null) {
        this.loadMessages(this.openRoom.id, false);
      }
    });
    if (this.pollTimer < 0) {
      this.pollTimer = setInterval(() => {
        this.refreshRooms();
        if (this.openRoom !== null) {
          this.loadMessages(this.openRoom.id, false);
        }
      }, 8000);
    }
  }

  async refreshRooms(): Promise<void> {
    try {
      this.rooms = await ApiClient.shared.rooms();
    } catch (e) {
      this.errorText = (e as Error).message;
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
      await this.refreshRooms();
      this.startRealtime();
      this.tab = 0;
    } catch (e) {
      this.errorText = (e as Error).message;
    }
    this.loading = false;
  }

  async openRoomById(room: GcRoom): Promise<void> {
    this.openRoom = room;
    this.messages = [];
    await this.loadMessages(room.id, true);
    ApiClient.shared.markRead(room.id);
  }

  async loadMessages(roomId: number, replace: boolean): Promise<void> {
    try {
      const after = replace || this.messages.length === 0
        ? undefined : this.messages[this.messages.length - 1].id;
      const fresh = await ApiClient.shared.messages(roomId, after);
      if (replace) {
        this.messages = fresh;
      } else if (fresh.length > 0) {
        const known = new Set<number>(this.messages.map((m: GcMessage) => m.id));
        this.messages = this.messages.concat(fresh.filter((m: GcMessage) => !known.has(m.id)));
      }
    } catch (e) {
      this.errorText = (e as Error).message;
    }
  }

  async doSend(): Promise<void> {
    const room = this.openRoom;
    const text = this.draft.trim();
    if (room === null || text.length === 0 || this.sending) {
      return;
    }
    this.sending = true;
    this.draft = '';
    try {
      const msg = await ApiClient.shared.send(room.id, text);
      this.messages = this.messages.concat([msg]);
      await this.refreshRooms();
    } catch (e) {
      this.errorText = (e as Error).message;
      this.draft = text;
    }
    this.sending = false;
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

  async openPreview(name: string, path: string): Promise<void> {
    try {
      const html = await ApiClient.shared.previewText(path);
      this.previewTitle = name;
      this.previewHtml = html;
      this.webController.loadData(html, 'text/html', 'utf-8', '', '');
    } catch (e) {
      this.errorText = (e as Error).message;
    }
  }

  @Builder
  loginPage() {
    Column({ space: 14 }) {
      DaisyMark({ size: 76 })
      Text('daisy').fontSize(30).fontWeight(FontWeight.Bold).fontColor(INK)
      Text('和 daisy 私聊、群聊，工具技能随手开关')
        .fontSize(14).fontColor(MUTED)
      TextInput({ placeholder: '服务器地址', text: this.serverUrl })
        .onChange((v: string) => { this.serverUrl = v; })
        .backgroundColor('#FFFFFF').borderRadius(12).height(48)
      TextInput({ placeholder: '用户名', text: this.username })
        .onChange((v: string) => { this.username = v; })
        .backgroundColor('#FFFFFF').borderRadius(12).height(48)
      if (this.registerMode) {
        TextInput({ placeholder: '显示名', text: this.displayName })
          .onChange((v: string) => { this.displayName = v; })
          .backgroundColor('#FFFFFF').borderRadius(12).height(48)
      }
      TextInput({ placeholder: '密码', text: this.password })
        .type(InputType.Password)
        .onChange((v: string) => { this.password = v; })
        .backgroundColor('#FFFFFF').borderRadius(12).height(48)
      Button(this.registerMode ? '注册并登录' : '登录')
        .width('100%').height(50).borderRadius(14)
        .backgroundColor(BLUE).fontColor('#FFFFFF').fontSize(16)
        .onClick(() => { this.doLogin(); })
      Button(this.registerMode ? '已有账号，去登录' : '没有账号，去注册')
        .backgroundColor(Color.Transparent).fontColor(BLUE)
        .onClick(() => { this.registerMode = !this.registerMode; })
      if (this.errorText.length > 0) {
        Text(this.errorText).fontSize(13).fontColor('#C0392B')
      }
    }
    .padding(24)
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(PAPER)
  }

  @Builder
  messageBubble(msg: GcMessage) {
    Column({ space: 4 }) {
      Text(msg.sender_name).fontSize(12).fontColor(MUTED)
      Text(displayText(msg.content)).fontSize(15).fontColor(INK)
      ForEach(previewLinks(msg.content), (link) => {
        Button(link.name)
          .fontSize(13).fontColor(BLUE).backgroundColor('#E8F1FA').borderRadius(10)
          .onClick(() => { this.openPreview(link.name, link.path); })
      })
      if (msg.file !== undefined) {
        Text(`附件：${msg.file.name}`).fontSize(13).fontColor(BLUE)
      }
    }
    .alignItems(HorizontalAlign.Start)
    .padding(10)
    .backgroundColor(this.me !== null && msg.sender_id === this.me.id ? '#DCEBFA' : '#FFFFFF')
    .borderRadius(14)
    .margin({ left: 12, right: 12, top: 4, bottom: 4 })
  }

  @Builder
  roomPage(room: GcRoom, isHome: boolean) {
    Column() {
      Row() {
        if (!isHome) {
          Button('‹').fontSize(24).backgroundColor(Color.Transparent).fontColor(INK)
            .onClick(() => { this.openRoom = null; this.refreshRooms(); })
        }
        Text(room.title).fontSize(18).fontWeight(FontWeight.Bold).fontColor(INK)
        Blank()
      }
      .width('100%').padding({ left: 12, right: 12, top: 10, bottom: 6 })

      if (isHome && this.messages.length === 0) {
        Column({ space: 10 }) {
          DaisyMark({ size: 64 })
          Text(`你好，${this.me?.display_name ?? ''}`).fontSize(20)
            .fontWeight(FontWeight.Bold).fontColor(INK)
          Text('今天想完成什么？').fontSize(15).fontColor(MUTED)
          ForEach(['帮我做一个网页', '画一张图', '查一下今天的新闻'], (tip: string) => {
            Button(tip).backgroundColor('#FFFFFF').fontColor(INK).borderRadius(14)
              .onClick(() => { this.draft = tip; })
          })
        }
        .width('100%').padding(20).alignItems(HorizontalAlign.Center)
      }

      List() {
        ForEach(this.messages, (msg: GcMessage) => {
          ListItem() {
            this.messageBubble(msg)
          }
        }, (msg: GcMessage) => `${msg.id}`)
      }
      .layoutWeight(1)
      .width('100%')

      Row({ space: 8 }) {
        TextInput({ placeholder: '发消息，@daisy 唤起助手', text: this.draft })
          .onChange((v: string) => { this.draft = v; })
          .onSubmit(() => { this.doSend(); })
          .layoutWeight(1).height(46).borderRadius(23).backgroundColor('#FFFFFF')
        Button(this.sending ? '…' : '发送')
          .height(46).borderRadius(23).backgroundColor(BLUE).fontColor('#FFFFFF')
          .onClick(() => { this.doSend(); })
      }
      .width('100%').padding(10)
    }
    .width('100%').height('100%').backgroundColor(PAPER)
  }

  @Builder
  groupsPage() {
    Column({ space: 10 }) {
      Text('群聊').fontSize(22).fontWeight(FontWeight.Bold).fontColor(INK)
        .width('100%').padding({ left: 16, top: 14 })
      Row({ space: 8 }) {
        TextInput({ placeholder: '新群名称', text: this.newRoomTitle })
          .onChange((v: string) => { this.newRoomTitle = v; })
          .layoutWeight(1).height(44).borderRadius(12).backgroundColor('#FFFFFF')
        Button('建群').backgroundColor(BLUE).fontColor('#FFFFFF').borderRadius(12)
          .onClick(async () => {
            if (this.newRoomTitle.trim().length === 0) {
              return;
            }
            try {
              await ApiClient.shared.createRoom(this.newRoomTitle.trim());
              this.newRoomTitle = '';
              await this.refreshRooms();
            } catch (e) {
              this.errorText = (e as Error).message;
            }
          })
      }.width('100%').padding({ left: 12, right: 12 })
      Row({ space: 8 }) {
        TextInput({ placeholder: '邀请码', text: this.joinCode })
          .onChange((v: string) => { this.joinCode = v; })
          .layoutWeight(1).height(44).borderRadius(12).backgroundColor('#FFFFFF')
        Button('加入').backgroundColor(BLUE).fontColor('#FFFFFF').borderRadius(12)
          .onClick(async () => {
            if (this.joinCode.trim().length === 0) {
              return;
            }
            try {
              await ApiClient.shared.joinRoom(this.joinCode.trim());
              this.joinCode = '';
              await this.refreshRooms();
            } catch (e) {
              this.errorText = (e as Error).message;
            }
          })
      }.width('100%').padding({ left: 12, right: 12 })

      List() {
        ForEach(this.groupRooms(), (room: GcRoom) => {
          ListItem() {
            Row({ space: 12 }) {
              DaisyMark({ size: 40 })
              Column({ space: 3 }) {
                Text(room.title).fontSize(16).fontWeight(FontWeight.Medium).fontColor(INK)
                Text(room.last_msg ?? '').fontSize(13).fontColor(MUTED).maxLines(1)
              }.alignItems(HorizontalAlign.Start).layoutWeight(1)
              if (room.unread > 0) {
                Text(`${room.unread}`).fontSize(12).fontColor('#FFFFFF')
                  .backgroundColor(BLUE).borderRadius(10).padding(5)
              }
            }
            .width('100%').padding(12).backgroundColor('#FFFFFF').borderRadius(14)
            .margin({ left: 12, right: 12, top: 4, bottom: 4 })
            .onClick(() => { this.openRoomById(room); })
          }
        }, (room: GcRoom) => `${room.id}`)
      }.layoutWeight(1).width('100%')
    }
    .width('100%').height('100%').backgroundColor(PAPER)
  }

  @Builder
  toolsPage() {
    Column({ space: 10 }) {
      Text('工具 / 技能').fontSize(22).fontWeight(FontWeight.Bold).fontColor(INK)
        .width('100%').padding({ left: 16, top: 14 })
      if (this.caps !== null) {
        Text(`模型：${this.caps.model}`).fontSize(14).fontColor(MUTED)
          .width('100%').padding({ left: 16 })
      }
      Button('刷新').backgroundColor(BLUE).fontColor('#FFFFFF').borderRadius(12)
        .margin({ left: 16 })
        .onClick(() => { this.loadCaps(); })
      Scroll() {
        Column({ space: 8 }) {
          if (this.caps !== null) {
            Text('工具').fontSize(16).fontWeight(FontWeight.Bold).fontColor(INK)
              .width('100%').padding({ left: 16, top: 8 })
            ForEach(this.caps.tools, (cap) => {
              Row() {
                Column({ space: 2 }) {
                  Text(cap.name).fontSize(15).fontColor(INK)
                  Text(cap.description ?? '').fontSize(12).fontColor(MUTED)
                }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                Toggle({ type: ToggleType.Switch, isOn: cap.enabled })
                  .onChange((on: boolean) => { this.toggleCap('tool', cap.id, on); })
              }
              .width('100%').padding(12).backgroundColor('#FFFFFF').borderRadius(14)
            })
            Text('技能').fontSize(16).fontWeight(FontWeight.Bold).fontColor(INK)
              .width('100%').padding({ left: 16, top: 8 })
            ForEach(this.caps.skills, (cap) => {
              Row() {
                Column({ space: 2 }) {
                  Text(cap.name).fontSize(15).fontColor(INK)
                  Text(cap.description ?? '').fontSize(12).fontColor(MUTED)
                }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                Toggle({ type: ToggleType.Switch, isOn: cap.enabled })
                  .onChange((on: boolean) => { this.toggleCap('skill', cap.id, on); })
              }
              .width('100%').padding(12).backgroundColor('#FFFFFF').borderRadius(14)
            })
          }
        }
        .padding({ left: 12, right: 12, bottom: 16 })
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
    Column({ space: 14 }) {
      Text('设置').fontSize(22).fontWeight(FontWeight.Bold).fontColor(INK)
        .width('100%').padding({ left: 16, top: 14 })
      DaisyMark({ size: 72 })
      Text(this.me?.display_name ?? '').fontSize(18)
        .fontWeight(FontWeight.Bold).fontColor(INK)
      Text(`@${this.me?.username ?? ''}`).fontSize(13).fontColor(MUTED)
      TextInput({ placeholder: '显示名', text: this.editName })
        .onChange((v: string) => { this.editName = v; })
        .width('100%').height(48).borderRadius(12).backgroundColor('#FFFFFF')
      Button('保存姓名').width('100%').height(48).borderRadius(14)
        .backgroundColor(BLUE).fontColor('#FFFFFF')
        .onClick(async () => {
          try {
            this.me = await ApiClient.shared.updateProfile(this.editName.trim());
          } catch (e) {
            this.errorText = (e as Error).message;
          }
        })
      Text(`服务器：${ApiClient.shared.serverUrl}`).fontSize(13).fontColor(MUTED)
      Button('退出登录').width('100%').height(48).borderRadius(14)
        .backgroundColor('#FFFFFF').fontColor('#C0392B')
        .onClick(async () => {
          await ApiClient.shared.logout();
          ApiClient.shared.stopEvents();
          this.me = null;
          this.rooms = [];
          this.openRoom = null;
          this.caps = null;
        })
      if (this.errorText.length > 0) {
        Text(this.errorText).fontSize(13).fontColor('#C0392B')
      }
    }
    .padding(20)
    .width('100%').height('100%')
    .alignItems(HorizontalAlign.Center)
    .backgroundColor(PAPER)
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
          .backgroundColor(this.tab === idx ? '#E3EEF9' : Color.Transparent)
          .borderRadius(22)
          if (idx === 1 && this.groupUnread() > 0) {
            Text(this.groupUnread() > 99 ? '99+' : `${this.groupUnread()}`)
              .fontSize(11).fontColor('#FFFFFF').backgroundColor(BLUE)
              .borderRadius(9).padding(4)
          }
        }
        .layoutWeight(1)
        .onClick(() => {
          this.tab = idx;
          if (idx !== 1) {
            this.openRoom = null;
          }
          if (idx === 0) {
            const room = this.privateRoom();
            if (room !== null) {
              this.openRoomById(room);
            }
          }
        })
      })
    }
    .width('92%')
    .padding(6)
    .backgroundColor('#FFFFFF')
    .borderRadius(28)
    .shadow({ radius: 16, color: '#22000000', offsetY: 4 })
    .margin({ bottom: 12 })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (this.loading && this.me === null) {
        Column({ space: 14 }) {
          DaisyMark({ size: 64 })
          LoadingProgress().width(36).height(36).color(BLUE)
        }
        .width('100%').height('100%')
        .justifyContent(FlexAlign.Center).backgroundColor(PAPER)
      } else if (this.me === null) {
        this.loginPage()
      } else if (this.previewHtml.length > 0) {
        // ArkWeb is used ONLY to render agent-generated HTML previews,
        // mirroring WKWebView/WebView usage in the iOS/Android clients.
        Column() {
          Row() {
            Button('‹').fontSize(24).backgroundColor(Color.Transparent).fontColor(INK)
              .onClick(() => { this.previewHtml = ''; this.previewTitle = ''; })
            Text(this.previewTitle).fontSize(16).fontColor(INK)
          }.width('100%').padding(10)
          Web({ src: 'about:blank', controller: this.webController })
            .layoutWeight(1).width('100%')
            .onControllerAttached(() => {
              this.webController.loadData(this.previewHtml, 'text/html', 'utf-8', '', '');
            })
        }.width('100%').height('100%').backgroundColor('#FFFFFF')
      } else if (this.tab === 1 && this.openRoom !== null) {
        this.roomPage(this.openRoom, false)
      } else if (this.tab === 0) {
        if (this.openRoom !== null && this.openRoom.kind === 'private_agent') {
          this.roomPage(this.openRoom, true)
        } else {
          Column({ space: 12 }) {
            DaisyMark({ size: 72 })
            Text(`你好，${this.me.display_name}`).fontSize(20)
              .fontWeight(FontWeight.Bold).fontColor(INK)
            Button('开始私聊').backgroundColor(BLUE).fontColor('#FFFFFF').borderRadius(14)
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
            if (room !== null && this.openRoom === null) {
              this.openRoomById(room);
            }
          })
        }
      } else if (this.tab === 1) {
        this.groupsPage()
      } else if (this.tab === 2) {
        this.toolsPage()
      } else {
        this.settingsPage()
      }

      if (this.me !== null && this.previewHtml.length === 0) {
        this.tabBar()
      }
    }
    .width('100%')
    .height('100%')
  }
}
