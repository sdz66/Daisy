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

- 头像上传、图片附件、语音消息尚未接入（设置页可改显示名）；
  后端接口已就绪，后续按 iOS/Android 客户端补齐。
- 本目录代码尚未在 DevEco Studio / 真机编译验证。
