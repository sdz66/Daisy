# daisy groupchat — 多租户群聊式 agent 工作区

2–3 个熟人/情侣共用一个 agent：群聊里 `@daisy` 才干活，每人有和 agent 的
私聊「悄悄话」，两人之间可私聊。聊天记录、上传文件存在 SQLite 数据库中。

groupchat 是 daisy 的一个 **channel 插件**
（`daisy/channels/groupchat/`），跑在 gateway 进程内，不再有独立的
demo 服务：HTTP API + SSE 由 channel 自己监听（默认 8766），agent 回合走
gateway 的 message bus，聊天 UI 在主 webui 里（8765）跨源调用本 API。

## 架构

```
手机浏览器 ──▶ gateway webui (:8765)          聊天 UI
        └───▶ groupchat channel API (:8766)   HTTP API + SSE，CORS 跨源
                    │  SQLite: users/sessions/rooms/members/messages/
                    │          files(blob)/reactions/invite_codes
                    │  @daisy / private_agent → bus inbound
                    │    chat_id=room-<id>, session_key=groupchat:room-<id>
                    ▼  agent 回复 → channel.send() 落库 + SSE 广播
              ~/.daisy/workspace/groupchat-rooms/<room_id>/  (每房间专属)
```

- **多租户**：注册/登录（pbkdf2 密码哈希 + HttpOnly session cookie，
  同时支持 `Authorization: Bearer <token>`），房间分 `group` /
  `private_dm` / `private_agent` 三种，非成员访问一律 403。
- **群聊**：建群、邀请码进群（7 天有效、限 10 次）、文件上传/下载。
  普通聊天 agent 不插嘴，`@daisy` 才触发；`private_agent` 悄悄话每条都触发。
- **IM 功能**：已读回执与未读角标、@成员提醒、在线状态与正在输入、
  引用回复、2 分钟内撤回（文件同步失效）、emoji 表情回应、房间内搜索、
  群公告、群管理（踢人/转让群主/改群名/退群，群主退群自动转让）、
  用户级 SSE 多端同步 + 断线按 `after=last_message_id` 补拉、
  `client_msg_id` 幂等（乐观发送/失败重发不会重复落库或重复触发 agent）。
- **流式**：agent 的 stream delta / tool hint / reasoning 只经房间 SSE
  广播（`delta` / `tool_hint` / `typing` / `reasoning_delta` 事件），
  不落库；最终回复落库为 daisy 消息并广播 `message` 事件。
- **存储**：消息与文件 blob 存 SQLite；上传文件同时同步到房间
  workspace 的 `uploads/`，agent 可直接处理；agent 回复里带的图片/文件
  也会作为文件消息落库。文件上限默认 10MB（`maxFileBytes`）。
- **workspace**：每房间一个目录 `workspaceRoot/<room_id>`，触发 agent 时
  把该路径写进 prompt 并放进 inbound metadata（`room_id` /
  `sender_name` / `workspace`）。配合 daisy 的 `restrictToWorkspace` +
  bwrap 沙箱把活动范围限制在 workspace 内。

## 配置

在 `~/.daisy/config.json` 里启用（字段均可省略，括号内为默认值）：

```json
{
  "channels": {
    "groupchat": {
      "enabled": true,
      "host": "0.0.0.0",
      "port": 8766,
      "dbPath": "~/.daisy/groupchat/groupchat.db",
      "workspaceRoot": "~/.daisy/workspace/groupchat-rooms",
      "allowRegister": true,
      "maxFileBytes": 10485760,
      "streaming": true
    }
  }
}
```

熟人都注册完后建议把 `allowRegister` 改为 `false` 并重启 gateway。

## 部署（香港 2核2G，docker compose）

```bash
git clone https://github.com/sdz66/daisy && cd daisy
export DAISY_CHANNELS=        # 不需要 whatsapp 等渠道时留空省资源
# 先按上节把 channels.groupchat 写进 ~/.daisy/config.json 并配好模型
docker compose up -d --build
curl http://127.0.0.1:8765/health   # gateway
curl http://127.0.0.1:8766/health   # groupchat API
```

compose 只剩 gateway 一个常驻服务，映射两个端口：`8765`（webui）与
`8766`（groupchat API），`18790` 仍只绑 127.0.0.1。数据都在宿主机
`~/.daisy` 卷里（DB 默认 `~/.daisy/groupchat/groupchat.db`，房间
workspace 默认 `~/.daisy/workspace/groupchat-rooms/`），重建容器不丢。
想把 groupchat 放到 80 端口，把 compose 里的 `8766:8766` 改成
`80:8766` 即可（前端 API 地址随之改）。

手机打开 `http://<服务器IP>:8765/` 进 webui 的群聊界面注册账号即可。
模型在 webui Settings → Models 里配置，或写进 `~/.daisy/config.json`；
未配模型时群聊照常可用，`@daisy` 会回复错误提示。

## 从旧 demo 服务迁移

旧版是独立容器（`groupchat/` 目录 + `groupchat-db` /
`groupchat-workspaces` 两个卷），新版已废弃该做法（旧目录保留未删，
确认迁移无误后可自行移除）。

- **数据库可直接复用**：新旧 schema 与迁移完全一致（启动时自动
  `ALTER TABLE` 补列、建 `reactions` 表与 `client_msg_id` 唯一索引）。
  把旧卷里的 `db/groupchat.db`（连同 `-wal`/`-shm` 若存在，先停旧容器）
  拷到宿主机 `~/.daisy/groupchat/groupchat.db`，或把 `dbPath` 直接
  指向旧文件位置，用户/房间/消息/文件/邀请码全部保留，旧 session
  cookie 也继续有效。
- **workspace**：把旧 `groupchat-workspaces` 卷内容拷到
  `~/.daisy/workspace/groupchat-rooms/`（每房间一个以 room_id 命名的
  目录，结构不变）。
- 旧环境变量（`GROUPCHAT_*`、`DAISY_GATEWAY_HTTP`、`DAISY_WEB_TOKEN`
  中 groupchat 用的部分）不再需要；对应设置改走上面的 config 字段。
  注意新版 agent 在 gateway 进程内运行，**能读到** `~/.daisy` 下的
  groupchat DB（旧版 DB 卷不挂进 gateway、agent 读不到）。靠
  `tools.restrictToWorkspace=true` + bwrap 沙箱限制其文件活动范围，
  生产务必保持开启（compose 叠加 `docker-compose.bwrap.yml`）。

## HTTP API（与旧 demo 一致，前端按此对接）

鉴权：`gc_session` cookie（HttpOnly、SameSite=Lax、30 天）或
`Authorization: Bearer <token>`；登录/注册响应在旧版 `{user}` 基础上
多返回 `token` 字段。GET 请求还接受 `?token=`（给 EventSource / 图片
标签用，优先用 cookie/Bearer，token 进 URL 有泄漏风险）。
CORS 反射 `Origin` 并允许 credentials：前端在 8765、API 在 8766
属同 host 不同端口（同站），cookie 用 `credentials:"include"` 即可
带上。错误响应统一 `{"error": "..."}` + 对应状态码。

| 方法 | 路径 | 说明 |
|---|---|---|
| GET | `/health` | `{"ok": true}` |
| POST | `/api/register` / `/api/login` / `/api/logout` | 注册（201）/登录/登出，响应 `{user, token}` |
| GET | `/api/me` | `{user}`，未登录 `user: null` |
| GET | `/api/rooms` | 我的房间列表（含 unread/mentioned/members 在线状态） |
| POST | `/api/rooms` | 建群 `{title}` → 201 `{room_id}` |
| POST | `/api/rooms/join` | 邀请码加入 `{code}` → `{room_id, title}` |
| GET | `/api/users` | 其他用户列表 |
| POST | `/api/dm` | 开私聊 `{user_id}` → `{room_id}`（已存在 200，新建 201） |
| GET | `/api/events` | 用户级 SSE（`room_message` / `room_update`） |
| GET | `/api/rooms/{id}/messages?before=&after=` | 消息列表（`after` 补拉） |
| POST | `/api/rooms/{id}/messages` | 发消息 `{content, reply_to_id?, client_msg_id?}` → 201 `{message, agent_triggered}`；幂等命中返回 200 且不重复触发 |
| GET | `/api/rooms/{id}/events` | 房间 SSE（`message`/`typing`/`presence`/`read`/`recall`/`reaction`/`announcement`/`room_update`/`member_left`/`delta`/`stream_end`/`tool_hint`/`reasoning_delta`/`reasoning_end`/`file_edit`） |
| POST | `/api/rooms/{id}/files` | 上传文件：`multipart/form-data` 字段 `file`（新），或旧版 raw body + `?name=` → 201 `{message}` |
| GET | `/api/files/{id}` | 下载文件 blob（撤回后 410） |
| POST | `/api/rooms/{id}/invite` | 生成邀请码 → 201 `{code, expires_in_days}` |
| POST | `/api/rooms/{id}/read` | 标记已读 `{message_id?}` |
| POST | `/api/rooms/{id}/typing` | 正在输入广播 |
| POST | `/api/rooms/{id}/announcement` | 群公告（群主）`{announcement}` |
| POST | `/api/rooms/{id}/rename` | 改群名（群主）`{title}` |
| POST | `/api/rooms/{id}/kick` | 踢人（群主）`{user_id}` |
| POST | `/api/rooms/{id}/transfer` | 转让群主 `{user_id}` |
| POST | `/api/rooms/{id}/leave` | 退群（群主自动转让） |
| POST | `/api/messages/{id}/recall` | 2 分钟内撤回自己的消息 |
| POST | `/api/messages/{id}/reactions` | 表情回应开关 `{emoji}` |
| GET | `/api/rooms/{id}/search?q=` | 房间内消息搜索 |

与旧 demo 的差异：① 登录/注册多返回 `token`，全接口支持 Bearer；
② 上传新增 multipart（raw 方式保留兼容）；③ 新增 CORS 与 OPTIONS；
④ SSE 新增 agent 流式事件（`delta` 等，见上），其余事件形状不变；
⑤ 不再 serve 静态前端（`/` 与 `/static/*` 已去掉，UI 在主 webui）；
⑥ `search` 空 `q` 也先做成员校验（非成员 403，旧版直接返回空）；
⑦ agent 失败回复由 gateway 的 turn failure 通知生成（旧版是自写文案）。

## 安全边界

- 8765/8766 默认对公网开放（手机直连）。当前是 HTTP 明文（IP 直连）；
  绑定域名后应在前面加 Caddy/Nginx 做 HTTPS，并相应收紧 compose
  端口绑定。熟人小圈子、关注册后风险可控，但不要把邀请码公开。
- 密码 pbkdf2-sha256（20 万轮）哈希；session cookie HttpOnly +
  SameSite=Lax。HTTPS 下应再给 cookie 加 `Secure`（需改代码或在
  反代层处理）。
- agent 的 shell 能力受 daisy 配置约束：生产务必保持
  `tools.restrictToWorkspace=true`，Linux 上开启
  `"tools.exec.sandbox":"bwrap"`。沙箱不隔离网络。注意上文迁移一节
  关于 DB 可见性的变化。
- 备份：宿主机 `~/.daisy`（含 config、groupchat DB、房间 workspace）。

## 本地开发/测试

```bash
python -m pytest daisy/channels/groupchat/tests -q
```

覆盖 store 单元（注册/邀请/幂等/已读/撤回/群管理/旧 DB 迁移）与
aiohttp API 冒烟（注册→建群→邀请加入→发消息→`@daisy` 触发 inbound→
`send()` 回写落库、非成员 403、`client_msg_id` 幂等、multipart/raw
上传、SSE、CORS）。需项目依赖环境（aiohttp/pydantic/pytest 等，
`uv sync` 或 docker 镜像内均可）。
