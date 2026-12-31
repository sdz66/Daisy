# daisy 鸿蒙客户端（HarmonyOS NEXT）

原生 ArkTS + ArkUI 声明式开发，不是 Web 包壳。主框架、登录、四图标导航、
私聊/群聊、工具技能、设置均为原生页面，直连现有后端
`https://daisy-shan.duckdns.org` 的 `/gc-api`（Bearer 登录、SSE 实时事件、
capabilities 开关、preview 预览）。ArkWeb 仅用于渲染 daisy 生成的 HTML
预览，和 iOS 的 WKWebView、Android 的 WebView 用途一致。

## 结构

- `AppScope/` — 应用级配置与图标（现有 logo 资源处理）
- `entry/src/main/module.json5` — entry 模块、EntryAbility、INTERNET 权限
- `entry/src/main/ets/entryability/EntryAbility.ets` — UIAbility 入口
- `entry/src/main/ets/pages/Index.ets` — 登录 / 私聊 / 群聊 / 工具技能 / 设置
  四图标导航（图标为 ArkUI 形状绘制，无文字图标）、房间消息、HTML 预览
- `entry/src/main/ets/common/ApiClient.ets` — 原生 HTTP/SSE 客户端
  （`@kit.NetworkKit`），token 与服务器地址存 Preferences
- `entry/src/main/ets/common/Models.ets` — 与 iOS/Android 一致的数据模型

## 构建

1. 用 DevEco Studio（HarmonyOS NEXT / API 12+）打开本目录
   `clients/harmony/`。
2. 等待 ohpm 依赖同步完成，选择 `entry` 模块。
3. 连接鸿蒙真机或启动模拟器，点 Run 构建安装。
4. 首次打开填服务器地址（默认 `https://daisy-shan.duckdns.org`），
   用 daisy 账号登录；没有账号可在登录页切换注册。

签名：在 DevEco Studio 的 Project Structure > Signing Configs 里
勾选 Automatically generate signature（需华为开发者账号）。

## 说明

- 已对照 Web 版补齐：私聊、群聊/悄悄话、建群/邀请码/DM、房间搜索与
  消息搜索、引用回复/撤回/表情回应/复制、已读回执、打字与工具提示、
  @ 补全、公告/改名/邀请文本/成员在线/转让群主/移出/退出、附件与图片
  上传、语音录制发送与播放、头像显示与上传、HTML/Markdown/CSV/代码/
  图片/音频/视频/PDF 预览、工具技能开关、设置改名/换服务器/退出确认。
  ArkWeb 仅渲染 HTML/PDF 预览，其余均为 ArkTS/ArkUI 原生实现。
- Web 版私聊的话题列表（原 WebUI chat）不在 groupchat API 内，鸿蒙私聊
  使用 private_agent 房间；其余 groupchat 功能已对照实现。
- 鸿蒙特色适配：分层图标（前景透明 PNG + 背景纯色，1024×1024，
  app.json5 与 EntryAbility 均引用 $media:layered_image）；深浅色
  跟随系统（resources/base 与 resources/dark 同名语义色 token，
  页面统一 $r('app.color.*') 引用，启动窗背景同理）；沉浸式
  安全区（根布局 expandSafeArea 延伸背景绘制、avoid_cutout
  挖孔避让、键盘 RESIZE 避让）；图标按钮无障碍文本、点击热区
  ≥40vp、字号 ≥12vp（通用应用 UX 体验标准）。
- 本目录代码尚未在 DevEco Studio / 真机编译验证。
