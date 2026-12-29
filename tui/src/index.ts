import type { DaisyTui as App, AppOptions } from "./app"
import { desktopConnectionSource } from "./platform/desktop"

if (process.argv.slice(2).join(" ") === "--render-mermaid") {
  const { runDiagramWorker } = await import("./rendering/mermaid/worker")
  await runDiagramWorker()
  process.exit(0)
}
if (process.argv.slice(2).join(" ") === "--desktop-protocol") {
  process.stdout.write("1\n")
  process.exit(0)
}
// In Bun's compiled async import cycle, loading the app first can expose an uninitialized CliRenderer.
await import("@opentui/core")
const { DaisyTui, sessionExitMessage } = await import("./app")
const desktop = desktopConnectionSource()

const TUI_DETACH_EXIT_CODE = 90

function themePreference(): AppOptions["theme"] {
  const value = process.env.DAISY_TUI_THEME?.trim() || "auto"
  if (value === "auto" || value === "dark" || value === "light") return value
  throw new Error("DAISY_TUI_THEME must be auto, dark, or light")
}

function initialViewPreference(): AppOptions["initialView"] {
  const value = process.env.DAISY_TUI_OPEN?.trim().toLowerCase() || ""
  if (!value) return undefined
  if (value === "config") return "config"
  throw new Error("DAISY_TUI_OPEN must be config")
}

const workspace = process.env.DAISY_TUI_WORKSPACE?.trim() || ""
const bootstrapUrl = process.env.DAISY_TUI_BOOTSTRAP_URL?.trim() || ""
const wsUrl = process.env.DAISY_TUI_WS_URL?.trim() || ""
const healthUrl = process.env.DAISY_TUI_HEALTH_URL?.trim() || ""
const gatewayStopCommand = process.env.DAISY_TUI_GATEWAY_STOP_COMMAND?.trim()
  || "daisy gateway stop"
if (!desktop && !bootstrapUrl && !wsUrl) {
  throw new Error("DAISY_TUI_BOOTSTRAP_URL or DAISY_TUI_WS_URL is required")
}
const options: AppOptions = {
  ...(desktop ? { resolveConnection: desktop.resolve, desktopGatewayId: desktop.gatewayId } : bootstrapUrl
    ? {
        bootstrapUrl,
        bootstrapSecret: process.env.DAISY_TUI_BOOTSTRAP_SECRET?.trim() || "",
        healthUrl: healthUrl || undefined,
      }
    : { wsUrl }),
  apiUrl: process.env.DAISY_TUI_API_URL?.trim() || "",
  apiToken: process.env.DAISY_TUI_API_TOKEN?.trim() || "",
  chatId: process.env.DAISY_TUI_CHAT_ID?.trim() || undefined,
  model: process.env.DAISY_TUI_MODEL?.trim() || "unknown model",
  modelPreset: process.env.DAISY_TUI_MODEL_PRESET?.trim() || "default",
  workspace,
  version: process.env.DAISY_TUI_VERSION?.trim() || "dev",
  access: process.env.DAISY_TUI_ACCESS?.trim() || "workspace access",
  theme: themePreference(),
  initialView: initialViewPreference(),
  onDetach: (chatId) => {
    process.exitCode = TUI_DETACH_EXIT_CODE
    process.stdout.write("Detached; the agent continues in the background.\n")
    if (!desktop && chatId) process.stdout.write(sessionExitMessage(chatId))
    process.stdout.write(desktop ? "Desktop remains running. Reconnect with daisy.\n" : `Stop it with: ${gatewayStopCommand}\n`)
  },
  onExit: (chatId) => {
    process.stdout.write(desktop ? "Disconnected from Desktop; its backend remains running.\n" : sessionExitMessage(chatId))
  },
}

let app: App | undefined
let shuttingDown = false

const shutdown = (code = 0) => {
  if (shuttingDown) return
  shuttingDown = true
  app?.stop()
  process.exitCode = code
}

for (const signal of ["SIGHUP", "SIGINT", "SIGTERM"] as const) {
  process.once(signal, () => shutdown())
}
process.once("exit", () => app?.stop())
process.once("uncaughtException", (error) => {
  shutdown(1)
  process.stderr.write(desktop ? "Desktop terminal connection failed. No backend was started.\n" : `${error instanceof Error ? error.stack || error.message : String(error)}\n`)
})
process.once("unhandledRejection", (error) => {
  shutdown(1)
  process.stderr.write(desktop ? "Desktop terminal connection failed. No backend was started.\n" : `${error instanceof Error ? error.stack || error.message : String(error)}\n`)
})

app = await DaisyTui.create(options)
if (shuttingDown) app.stop()
else await app.start()
