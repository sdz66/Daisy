# daisy iOS 客户端

SwiftUI 原生客户端，对接现有 daisy 后端，不需要改服务器。

## 构建运行

1. 用 Xcode 15+ 打开 `Daisy.xcodeproj`。
2. 选中 Daisy target，在 Signing & Capabilities 里选自己的 Team。
3. 选 iPhone 模拟器或真机，Run。

最低系统 iOS 16。

## 后端配置

默认后端 `https://daisy-shan.duckdns.org`，登录页和设置页可改服务器地址。
登录用群聊账号（和网站密码不是同一个），接口走现有 `/gc-api`：

- 登录/注册：`POST /gc-api/api/login|register`，Bearer token
- 房间/消息：`/gc-api/api/rooms`、`/api/rooms/{id}/messages`
- 实时：SSE `/gc-api/api/events`
- 工具技能：`/gc-api/api/capabilities`
- 头像姓名：`/gc-api/api/me/profile`、`/api/me/avatar`
- 成品预览：`/gc-api/api/rooms/{id}/preview/<path>`，HTML 用 WKWebView 内嵌

## 功能

底部四导航（纯图标）：私聊首页（和 daisy 悄悄话）、群聊、工具技能、设置（头像/姓名）。
对照 Web 版补齐：语音消息录制/播放、引用/撤回/表情回应、已读回执、聊天搜索、
群公告、群管理（改名/邀请码/成员在线/踢人/转让/退出/悄悄话）、打字与在线状态、
@补全、未读与 @我 徽标、流式回复与工具提示、加载更早消息、图片/文件附件。
预览卡覆盖 html/图片/PDF/Markdown/CSV/代码/音频/视频。液态玻璃：iOS 26+ 用官方 glassEffect（regular+interactive，胶囊导航栏），
低版本回退 ultraThinMaterial 系统材质；玻璃只用于导航/控制层，内容卡用语义色。
图标为绘制图形/SF Symbols，不用文字做图标。

## 说明

本目录在无 Xcode 的环境编写，未做真机编译验证；首次打开若有签名/图标
占位提示，按 Xcode 提示选 Team 即可。App 图标为占位，需补 1024 图。

## iOS 原生规范核对（参照 Apple HIG / SwiftUI 文档）

- 导航：NavigationStack + searchable/refreshable/toolbar 系统组件，自定义四图标
  胶囊栏带 VoiceOver 标签、未读数朗读与 isSelected trait，触控区 ≥44pt。
- Dynamic Type：正文/图标用文本样式（.title2 等）随系统字号缩放，无固定字号正文。
- 深色模式：语义色（primary/secondary/systemBackground）+ 品牌蓝，自动适配。
- 无障碍：图标按钮全有 accessibilityLabel，消息有 accessibilityActions
  （引用/复制/撤回），装饰图 accessibilityHidden，减弱动态效果时不做滚动动画。
- 权限：PhotosPicker 免相册权限；麦克风 usage 文案 + iOS 17
  AVAudioApplication.requestRecordPermission，拒绝时引导去系统设置。
- 安全：登录 token 存 Keychain（旧 UserDefaults 自动迁移），不落明文偏好。
- 推送预留：设置页主动开启才请求 UNUserNotificationCenter 授权并注册 APNs，
  device token 本地保存，待后端接入；需在 Xcode 开 Push Notifications capability。
- 隐私：PrivacyInfo.xcprivacy 声明 UserDefaults 必需理由 CA92.1，无追踪。
