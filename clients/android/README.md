# daisy 安卓客户端

Kotlin + Jetpack Compose 原生客户端，对接现有 daisy 后端，不需要改服务器。
与 `clients/ios/` 功能对齐：底部四导航纯图标（私聊首页 / 群聊 / 工具技能 / 设置），
图标全部为代码绘制的矢量图形，不用文字做图标。

## 功能

- 登录：网站密码（WebUI 访问密码，走 `GET /auth/token` 校验，不落盘）
  + 群聊账号（`/gc-api/api/login`，也支持注册）；服务器地址可改。
- 私聊首页：问候 + 建议 chips + 输入框，和 daisy 私聊（`private_agent` 房间）。
- 群聊：列表/搜索、建群、邀请码加入、房间内生成邀请码、发消息、@daisy 按钮、
  图片/文件附件上传。
- 工具技能：`/gc-api/api/capabilities` 真实开关（乐观更新，失败回滚到服务器状态）。
- 设置：头像上传（`me/avatar`）、姓名（`me/profile`）、服务器地址、退出登录确认。
- 聊天内预览：agent 发的 HTML 成品在气泡下用 WebView 内嵌渲染，可全屏展开；
  图片附件内嵌缩略图，文档/文本全屏预览。
- 实时：SSE `/gc-api/api/events`（Bearer 鉴权）+ 8 秒轮询兜底补消息。
- Android 原生特色（参照官方 Material 3 / Compose 文档）：
  Material You 动态取色（Android 12+，设置里可关、回退品牌色）、
  edge-to-edge 全面屏、预测性返回手势（`enableOnBackInvokedCallback`）、
  后台新消息本地通知（通知渠道 + Android 13 运行时权限，点通知直达房间；
  无 FCM，进程被杀后不推送）、系统照片选择器换头像（免存储权限）、
  麦克风权限二次说明、主题图标 monochrome 层（Android 13+）、
  Android 12+ SplashScreen、ViewModel 抗旋转、导航状态可恢复、
  大屏/折叠屏内容限宽居中、无障碍（Tab 角色/选中态/未读播报、48dp 触控目标）。
- 安全：会话 token 用 Android Keystore AES-GCM 加密落盘，
  Auto Backup / 设备迁移均排除该 prefs 文件。

## 构建运行

需要 JDK 17、Android SDK 34（Android Studio 自带）。

1. 用 Android Studio 打开 `clients/android/` 目录，Sync 后 Run 即可
   （最低系统 Android 8.0 / API 26）。
2. 命令行（有 Gradle 8.7 时）：

   ```bash
   cd clients/android
   gradle :app:assembleDebug      # app/build/outputs/apk/debug/app-debug.apk
   gradle :app:assembleRelease    # 未签名 release APK
   ```

   release 目前未签名（`app-release-unsigned.apk`，不能直接安装）；
   要发正式版，在 `app/build.gradle.kts` 加 `signingConfig`，
   keystore 不要进 git。

3. CI：`.github/workflows/android.yml` 在 push（改动本目录时）、
   手动触发和打 `android-v*` tag 时构建 debug + release APK 并上传 artifact；
   tag 时还会发 GitHub Release 并附上两个 APK。例如：

   ```bash
   git tag android-v0.1.0 && git push origin android-v0.1.0
   ```

> 说明：本目录是在没有 Java / Android SDK 的环境里写的，**未做本地编译验证**，
> 只做了结构与语法自检。仓库里还没有 `gradlew` / `gradle-wrapper.jar`
> （`gradle/wrapper/gradle-wrapper.properties` 已就位，指向 Gradle 8.7）；
> Android Studio 首次打开会提示生成 wrapper，或在有 Gradle 的机器上跑
> `gradle wrapper --gradle-version 8.7` 后把生成的 `gradlew*` 和
> `gradle/wrapper/gradle-wrapper.jar` 提交进来。CI 用 setup-gradle 提供
> Gradle，不依赖 wrapper。

## 接口

默认后端 `https://daisy-shan.duckdns.org`，登录页和设置页可改。

| 用途 | 接口 |
| --- | --- |
| 网站密码校验 | `GET /auth/token`，`Authorization: Bearer <网站密码>` |
| 登录/注册/退出 | `POST /gc-api/api/login` / `register` / `logout`，返回 Bearer token |
| 当前用户 | `GET /gc-api/api/me` |
| 房间列表/建群/邀请码加入 | `GET/POST /gc-api/api/rooms`、`POST /gc-api/api/rooms/join` |
| 生成邀请码 | `POST /gc-api/api/rooms/{id}/invite` |
| 消息 | `GET/POST /gc-api/api/rooms/{id}/messages`（`?after=` 增量拉取） |
| 附件上传/下载 | `POST /gc-api/api/rooms/{id}/files`（multipart）、`GET /gc-api/api/files/{id}` |
| 已读 | `POST /gc-api/api/rooms/{id}/read` |
| 实时事件 | SSE `GET /gc-api/api/events` |
| 工具技能 | `GET/POST /gc-api/api/capabilities` |
| 姓名/头像 | `POST /gc-api/api/me/profile`、`POST /gc-api/api/me/avatar`、`GET /gc-api/api/users/{id}/avatar` |
| 成品预览 | `GET /gc-api/api/rooms/{id}/preview/<path>`（带 Bearer 拉取后本地渲染） |

网络层只用平台自带的 `HttpURLConnection` + `org.json`，无第三方网络库。
App 图标由 `webui/public/brand/daisy_icon_512.png` 生成各密度 mipmap
和 adaptive icon（`mipmap-anydpi-v26/`）。

## 目录

```
clients/android/
  settings.gradle.kts / build.gradle.kts / gradle.properties
  gradle/wrapper/gradle-wrapper.properties
  app/build.gradle.kts
  app/src/main/AndroidManifest.xml
  app/src/main/java/com/daisy/app/
    MainActivity.kt        入口 + 纯图标底部导航
    Models.kt              API 数据模型（与 iOS 对齐）
    ApiClient.kt           网站密码 + gc-api + SSE
    AppState.kt            会话/房间/SSE 状态
    ui/Icons.kt            绘制矢量图标 + daisy 标志
    ui/LoginScreen.kt      登录（网站密码 + 账号）
    ui/RoomScreen.kt       私聊/群聊房间、附件、@daisy、邀请码
    ui/GroupsScreen.kt     群聊列表/建群/邀请码加入
    ui/ToolsScreen.kt      工具技能开关
    ui/SettingsScreen.kt   头像/姓名/服务器/退出
    ui/Preview.kt          HTML WebView 内嵌与全屏预览
    ui/Components.kt       头像等通用组件
    ui/Theme.kt            品牌色主题
  app/src/main/res/        图标 mipmap、adaptive icon、主题
```
