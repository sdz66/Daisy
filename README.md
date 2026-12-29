<picture>
  <source media="(prefers-color-scheme: dark)" srcset="./images/readme-cover-dark.svg">
  <img alt="Daisy README 封面" src="./images/readme-cover-light.svg">
</picture>

# Daisy

**Daisy** 是一个轻量、可自托管的个人 AI 助理工作台：一个 Python 网关同时驱动浏览器 WebUI、终端 TUI、桌面应用和常用聊天软件，让 AI Agent 在你的工作区里真正干活。

> Python ≥ 3.11 · MIT · 当前版本 0.5.1

## 核心特性

### 多端工作台

- **WebUI**：React + TypeScript + Vite 构建的浏览器工作台，内置 15 种语言；支持多话题/多窗格、流式回复、工具调用轨迹、文件差异与预览、临时对话、命令面板。
- **移动 Web 体验**：针对手机尺寸专项适配；首页采用 Liquid Glass 液态玻璃组件（`webui/src/components/liquid-glass`），可直接从手机浏览器添加到主屏幕，或通过二维码配对（`daisy mobile pair`）连接网关。
- **终端 TUI 与 CLI**：Bun + TypeScript 的终端界面（`tui/`），以及 `daisy` / `daisy agent` 命令行交互。
- **桌面端**：macOS（Swift）、Windows（C#）与 Linux 原生外壳及安装器（`desktop/`）。
- **聊天渠道插件**：Telegram、Discord、Slack、飞书、微信、QQ、钉钉、企业微信、Matrix、Mattermost、Email、WhatsApp、Linear 等，可在 WebUI 的 Channels 页面通过表单或二维码接入。

### Agent 能力

- 在工作区内读写文件、执行 Shell（Linux 使用 `bwrap`、macOS 使用 Seatbelt 沙箱）、应用补丁、网页搜索与抓取
- MCP 服务器、CLI Apps、子代理（Subagent）、定时任务（Automations）、图片生成
- 长期记忆（`memory/` 与 Dream 后台整理）、技能（Skills）与技能市场、目标（Goals）
- PDF / Word / Excel / PowerPoint 文档处理、上下文自动压缩

### 模型与 Provider

支持 OpenRouter、Anthropic、OpenAI、DeepSeek、Azure OpenAI、AWS Bedrock、xAI、GitHub Copilot / Codex（OAuth）、ModelScope，以及 OpenAI 兼容端点、Ollama、vLLM、LM Studio 等本地模型。支持模型预设（Model Presets）与备选模型回退（Fallback）。

### 工作区与安全

- 每个话题可选择独立的项目目录，并在 **仅限当前目录** 与 **完全访问** 两种模式间切换
- 文件读写边界限制、路径穿越防护，可启用内核级 Shell 沙箱
- 建议使用非 root 用户运行；密钥可用 `${ENV_VAR}` 引用；对外访问时设置 WebUI 口令（`tokenIssueSecret` / `DAISY_WEB_TOKEN`）

## 快速开始

### 环境要求

- Python 3.11 及以上
- 构建 WebUI 需要 Node.js（建议 20.19+ / 22.13+ / 24+）或 bun；Docker 部署会自动构建
- 一个可用的模型服务（云端 API Key 或本地 Ollama 等）

### 从源码安装

```bash
git clone https://github.com/sdz66/Daisy.git
cd Daisy
python3 -m venv .venv
source .venv/bin/activate
cd webui && npm ci && npm run build && cd ..
pip install -e .
daisy webui
```

首次启动会在 `~/.daisy/` 下创建配置、工作区和会话目录。打开 `http://127.0.0.1:8765`，在 **Settings → Models** 中添加 Provider 并创建模型预设即可开始对话。

没有浏览器或使用远程服务器时，也可以用终端向导完成初始化：

```bash
daisy onboard --wizard
```

### Docker 部署

```bash
cd Daisy
DAISY_WEB_TOKEN=<强随机口令> docker compose up -d
docker compose logs -f daisy-gateway
```

- WebUI：`http://<服务器地址>:8765`
- 健康检查：`http://127.0.0.1:18790/health`
- 数据目录：宿主机 `~/.daisy` 挂载到容器 `/home/daisy/.daisy`；如遇权限问题执行 `sudo chown -R 1000:1000 ~/.daisy`
- 首次构建会拉取 Node / Python 基础镜像并自动构建 WebUI；默认资源限额为 1 CPU / 1 GB，可按需调整 `docker-compose.yml` 的 `deploy.resources`

### 配置示例

编辑 `~/.daisy/config.json`：

```json
{
  "agents": {
    "defaults": {
      "workspace": "/srv/daisy/workspace",
      "modelPreset": "primary"
    }
  },
  "modelPresets": {
    "primary": { "provider": "deepseek", "model": "deepseek-flash" }
  },
  "channels": {
    "websocket": {
      "host": "127.0.0.1",
      "port": 8765,
      "tokenIssueSecret": "${DAISY_WEB_TOKEN}"
    }
  },
  "tools": {
    "restrictToWorkspace": true,
    "exec": { "sandbox": "bwrap" }
  }
}
```

更多配置项见 [docs/configuration.md](./docs/configuration.md)。

## 常用命令

| 命令 | 说明 |
|---|---|
| `daisy` / `daisy agent` | 交互式终端对话 |
| `daisy agent -m "你好"` | 单次非交互对话 |
| `daisy webui` | 启动网关并打开 WebUI（默认 8765） |
| `daisy gateway` | 运行后台网关（WebUI、渠道与自动化） |
| `daisy gateway install-service --manager systemd` | 安装为 systemd 用户服务并开机自启 |
| `daisy onboard --wizard` | 终端引导初始化配置 |
| `daisy status` | 查看当前配置、工作区与模型状态 |
| `daisy channels` / `daisy provider` / `daisy plugins` | 管理渠道、模型 Provider 与可选功能 |
| `daisy mobile pair --host https://<域名>` | 用二维码配对新手机设备 |
| `daisy remote pair` | 在服务器终端运行，与本地 daisy 建立 SSH 配对（无公网端口） |
| `daisy update` | 更新当前环境中的 daisy |

所有命令都支持 `--home <目录>` 指定独立实例根目录，从而在同一台机器上运行多个实例。

## 数据目录

默认位于 `~/.daisy/`：

| 路径 | 说明 |
|---|---|
| `config.json` | Provider、模型预设、渠道、工具与安全设置 |
| `workspace/` | Agent 长期记忆（`SOUL.md`、`USER.md`、`memory/`）、技能与生成文件 |
| `sessions/` | 会话历史（SQLite）与归档 |

## 项目结构

```text
Daisy/
├── daisy/            # Python 包：CLI、网关、Agent、工具、Providers、Channels、会话存储
├── webui/            # React + TypeScript + Vite + Tailwind WebUI（含 liquid-glass 组件）
├── packages/         # 前后端共享 TypeScript 契约（client-core / client-events）
├── tui/              # Bun + TypeScript 终端界面
├── desktop/          # macOS (Swift)、Windows (C#)、Linux 桌面外壳与安装器
├── docs/             # 使用与配置文档
├── scripts/          # 构建、发布与 CI 脚本
├── tests/            # Python 测试
├── images/           # 品牌图与 README 封面（品牌源文件在 images/brand/）
├── Dockerfile
├── docker-compose.yml
└── pyproject.toml
```

## 开发与测试

```bash
# Python
pip install -e ".[dev]"
pytest

# WebUI
cd webui
npm ci
npm run typecheck
npm test
npm run test:browser
npm run lint
```

## 文档

- [快速开始](./docs/quick-start.md)
- [核心概念](./docs/concepts.md)
- [配置说明](./docs/configuration.md)
- [Providers 与模型](./docs/providers.md)
- [聊天渠道](./docs/chat-apps.md)
- [WebUI 指南](./docs/webui.md)
- [部署说明](./docs/deployment.md)
- [命令行参考](./docs/cli-reference.md)
- [Python SDK](./docs/python-sdk.md)
- [安全说明](./SECURITY.md)

## 品牌

Daisy 的图标与视觉以八瓣雏菊为核心：

- **史迪仔蓝**：`#1A5FAF` → `#2B82D4` → `#57B3EE`，高光 `#8ED8F8`
- **银杏黄**：`#FFE27C` → `#F5C22F` → `#DFA015`

品牌源文件位于 [images/brand/](./images/brand/)。渐变字标在「关于」页以轮廓路径呈现，不依赖字体；主屏图标使用蓝色背景与金黄色花瓣，保证小尺寸下的对比度。

## 许可证

[MIT](./LICENSE) © sdz66 与 Daisy 贡献者。第三方组件与许可证信息见 [THIRD_PARTY_NOTICES.md](./THIRD_PARTY_NOTICES.md)。
