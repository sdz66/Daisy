import { useEffect, useRef, useState } from "react";
import { useTranslation } from "react-i18next";
import { MarkdownText } from "@/components/MarkdownText";
import { GlassLayer } from "@/components/liquid-glass/glass-layer";
import { Dialog, DialogContent, DialogTitle } from "@/components/ui/dialog";
import { Download, ExternalLink, File as FileIcon, Maximize2 } from "@/icons";
import { groupchatApi } from "@/lib/groupchat-api";
import { cn } from "@/lib/utils";
import { formatBytes } from "./shared";

/**
 * In-chat visualization for files daisy creates (or members upload).
 * Agent replies link workspace files as
 *   [name](/gc-api/api/rooms/<id>/preview/<path>)
 * and attachments carry a file id; both render here as a preview card
 * instead of a bare link: HTML in a sandboxed iframe, Markdown rendered,
 * PDF embedded, CSV as a table, code/text as a mono block, images inline.
 */

export interface PreviewRef {
  roomId: number;
  path: string; // workspace-relative, URL-decoded
  name: string;
}

const PREVIEW_LINK_RE =
  /\/(?:gc-api\/)?api\/rooms\/(\d+)\/preview\/([^\s)\]"'<>]+)/g;

/** Extract unique preview refs from a message body. */
export function extractPreviews(content: string): PreviewRef[] {
  const seen = new Set<string>();
  const refs: PreviewRef[] = [];
  for (const match of content.matchAll(PREVIEW_LINK_RE)) {
    const roomId = Number(match[1]);
    let path = match[2].replace(/[.,;:!?]+$/, "");
    try {
      path = decodeURIComponent(path);
    } catch { /* keep raw */ }
    const key = `${roomId}:${path}`;
    if (seen.has(key)) continue;
    seen.add(key);
    refs.push({ roomId, path, name: path.split("/").pop() || path });
  }
  return refs.slice(0, 4);
}

type PreviewKind =
  | "html" | "image" | "pdf" | "markdown" | "csv" | "code" | "audio" | "video" | "file";

const CODE_EXTS = new Set([
  "py", "js", "ts", "tsx", "jsx", "go", "rs", "java", "c", "h", "cpp", "hpp",
  "css", "json", "yaml", "yml", "toml", "sh", "sql", "xml", "ini", "log",
]);

export function previewKind(name: string, mime = ""): PreviewKind {
  const ext = name.split(".").pop()?.toLowerCase() ?? "";
  if (ext === "html" || ext === "htm" || mime === "text/html") return "html";
  if (mime.startsWith("image/") || ["png", "jpg", "jpeg", "gif", "webp", "svg", "bmp"].includes(ext)) return "image";
  if (ext === "pdf" || mime === "application/pdf") return "pdf";
  if (ext === "md" || ext === "markdown") return "markdown";
  if (ext === "csv" || ext === "tsv") return "csv";
  if (mime.startsWith("audio/") || ["mp3", "wav", "ogg", "m4a", "webm"].includes(ext) && mime.startsWith("audio")) return "audio";
  if (mime.startsWith("video/") || ["mp4", "mov"].includes(ext)) return "video";
  if (CODE_EXTS.has(ext) || ext === "txt" || mime.startsWith("text/")) return "code";
  return "file";
}

const MAX_TEXT_CHARS = 60_000;
const MAX_PREVIEW_BYTES = 10 * 1024 * 1024;

interface CardProps {
  name: string;
  mime?: string;
  size?: number;
  own?: boolean;
  loadBlob: () => Promise<Blob>;
}

export function PreviewCard({ name, mime = "", size, loadBlob }: CardProps) {
  const { t } = useTranslation();
  const kind = previewKind(name, mime);
  const [state, setState] = useState<"idle" | "loading" | "ready" | "error">("idle");
  const [objectUrl, setObjectUrl] = useState<string | null>(null);
  const [text, setText] = useState<string | null>(null);
  const [expanded, setExpanded] = useState(false);
  const rootRef = useRef<HTMLDivElement>(null);
  const loadRef = useRef(loadBlob);
  loadRef.current = loadBlob;

  const needsBlob = kind !== "file";
  const tooLarge = size !== undefined && size > MAX_PREVIEW_BYTES;

  // Load lazily once the card scrolls into view, so long histories
  // do not fetch every file at once.
  useEffect(() => {
    if (!needsBlob || tooLarge || state !== "idle") return;
    const el = rootRef.current;
    if (!el || typeof IntersectionObserver === "undefined") {
      setState("loading");
      return;
    }
    const observer = new IntersectionObserver(entries => {
      if (entries.some(e => e.isIntersecting)) {
        setState("loading");
        observer.disconnect();
      }
    }, { rootMargin: "200px" });
    observer.observe(el);
    return () => observer.disconnect();
  }, [needsBlob, tooLarge, state]);

  useEffect(() => {
    if (state !== "loading") return;
    let cancelled = false;
    let url: string | null = null;
    loadRef.current()
      .then(async blob => {
        if (cancelled) return;
        if (blob.size > MAX_PREVIEW_BYTES) {
          setState("error");
          return;
        }
        if (kind === "markdown" || kind === "csv" || kind === "code") {
          const raw = await blob.text();
          if (cancelled) return;
          setText(raw.length > MAX_TEXT_CHARS ? `${raw.slice(0, MAX_TEXT_CHARS)}\n…` : raw);
        } else {
          // Server may serve attachments as octet-stream; browsers then
          // refuse to render <img>/<iframe>. Rewrap with the real type.
          const ext = name.split(".").pop()?.toLowerCase() ?? "";
          const type = blob.type && blob.type !== "application/octet-stream" ? blob.type
            : { png: "image/png", jpg: "image/jpeg", jpeg: "image/jpeg", gif: "image/gif",
                webp: "image/webp", svg: "image/svg+xml", bmp: "image/bmp",
                html: "text/html", htm: "text/html", pdf: "application/pdf" }[ext] ?? blob.type;
          url = URL.createObjectURL(type === blob.type ? blob : new Blob([blob], { type }));
          setObjectUrl(url);
        }
        setState("ready");
      })
      .catch(() => { if (!cancelled) setState("error"); });
    // Do not revoke here: state flips loading->ready, which runs this
    // cleanup and would kill the blob URL the card is about to render.
    return () => { cancelled = true; };
  }, [state, kind]);

  useEffect(() => () => {
    if (objectUrl) URL.revokeObjectURL(objectUrl);
  }, [objectUrl]);

  const download = async () => {
    try {
      const blob = await loadRef.current();
      const url = URL.createObjectURL(blob);
      const a = document.createElement("a");
      a.href = url;
      a.download = name;
      a.click();
      setTimeout(() => URL.revokeObjectURL(url), 4000);
    } catch { setState("error"); }
  };

  const openExternal = async () => {
    if (objectUrl) {
      window.open(objectUrl, "_blank", "noopener");
      return;
    }
    try {
      const blob = await loadRef.current();
      const url = URL.createObjectURL(blob);
      window.open(url, "_blank", "noopener");
      setTimeout(() => URL.revokeObjectURL(url), 60_000);
    } catch { setState("error"); }
  };

  const body = (full: boolean) => {
    if (tooLarge) {
      return <p className="px-3 py-4 text-ui-label opacity-70">{t("groupchat.previewTooLarge")}</p>;
    }
    if (state === "error") {
      return <p className="px-3 py-4 text-ui-label opacity-70">{t("groupchat.previewFailed")}</p>;
    }
    if (state !== "ready") {
      return <p className="px-3 py-4 text-ui-label opacity-70">{t("groupchat.previewLoading")}</p>;
    }
    switch (kind) {
      case "html":
        // bg-white is the previewed document's own canvas (HTML/PDF assume a
        // white page), not chrome styling; the card around it uses tokens.
        return (
          <iframe
            title={name}
            src={objectUrl ?? undefined}
            sandbox="allow-scripts"
            className={cn("w-full border-0 bg-white", full ? "h-[78dvh]" : "h-64 sm:h-80")}
          />
        );
      case "pdf":
        return (
          <iframe
            title={name}
            src={objectUrl ?? undefined}
            sandbox=""
            className={cn("w-full border-0 bg-white", full ? "h-[78dvh]" : "h-72 sm:h-96")}
          />
        );
      case "image":
        return (
          <img
            src={objectUrl ?? undefined}
            alt={name}
            className={cn("w-full object-contain", full ? "max-h-[78dvh]" : "max-h-72")}
          />
        );
      case "audio":
        return <audio controls src={objectUrl ?? undefined} className="h-10 w-full" preload="metadata" />;
      case "video":
        return <video controls src={objectUrl ?? undefined} className={cn("w-full", full ? "max-h-[78dvh]" : "max-h-72")} preload="metadata" />;
      case "markdown":
        return (
          <div className={cn("overflow-auto px-3.5 py-2.5", full ? "max-h-[78dvh]" : "max-h-80")}>
            <MarkdownText className="!text-ui-body">{text ?? ""}</MarkdownText>
          </div>
        );
      case "csv":
        return <CsvTable text={text ?? ""} full={full} />;
      case "code":
        return (
          <pre className={cn(
            "overflow-auto whitespace-pre px-3.5 py-2.5 font-mono text-ui-micro leading-relaxed",
            full ? "max-h-[78dvh]" : "max-h-72",
          )}>{text}</pre>
        );
      default:
        return null;
    }
  };

  return (
    <div
      ref={rootRef}
      data-glass-host=""
      className="relative mt-1.5 w-full min-w-0 max-w-full overflow-hidden rounded-control text-start text-card-foreground"
    >
      <GlassLayer surface="hybrid" look={{ amount: 0.25 }} swell={false} pull={false} />
      <div className="flex items-center gap-2 px-2.5 py-1.5">
        <FileIcon className="h-4 w-4 shrink-0 opacity-80" />
        <span className="min-w-0 flex-1 truncate text-ui-label font-medium" title={name}>{name}</span>
        {size !== undefined && (
          <span className="shrink-0 text-ui-micro opacity-60">{formatBytes(size)}</span>
        )}
        {needsBlob && !tooLarge && (
          <button type="button" aria-label={t("groupchat.previewExpand")} title={t("groupchat.previewExpand")}
            className="shrink-0 rounded-full p-1 hover:bg-foreground/[0.08]"
            onClick={() => { if (state === "idle") setState("loading"); setExpanded(true); }}>
            <Maximize2 className="h-3.5 w-3.5" />
          </button>
        )}
        <button type="button" aria-label={t("groupchat.previewOpen")} title={t("groupchat.previewOpen")}
          className="shrink-0 rounded-full p-1 hover:bg-foreground/[0.08]"
          onClick={() => void openExternal()}>
          <ExternalLink className="h-3.5 w-3.5" />
        </button>
        <button type="button" aria-label={t("groupchat.previewDownload")} title={t("groupchat.previewDownload")}
          className="shrink-0 rounded-full p-1 hover:bg-foreground/[0.08]"
          onClick={() => void download()}>
          <Download className="h-3.5 w-3.5" />
        </button>
      </div>
      {needsBlob && <div className="border-t border-border/50">{body(false)}</div>}
      <Dialog open={expanded} onOpenChange={setExpanded}>
        <DialogContent className="max-h-[92dvh] w-[min(96vw,64rem)] max-w-none overflow-hidden p-3">
          <DialogTitle className="truncate pe-8 text-ui-heading">{name}</DialogTitle>
          <div className="min-w-0 overflow-hidden rounded-control border border-border/60">
            {body(true)}
          </div>
        </DialogContent>
      </Dialog>
    </div>
  );
}

function CsvTable({ text, full }: { text: string; full: boolean }) {
  const delimiter = text.includes("\t") && !text.split("\n")[0]?.includes(",") ? "\t" : ",";
  const rows = text.trim().split(/\r?\n/).slice(0, 101).map(line =>
    line.split(delimiter).map(cell => cell.trim().replace(/^"|"$/g, "")));
  if (!rows.length) return null;
  const [head, ...rest] = rows;
  return (
    <div className={cn("overflow-auto", full ? "max-h-[78dvh]" : "max-h-72")}>
      <table className="w-full border-collapse text-ui-micro">
        <thead>
          <tr>
            {head.map((cell, i) => (
              <th key={i} className="sticky top-0 border-b border-border/60 bg-card px-2.5 py-1.5 text-start font-semibold">
                {cell}
              </th>
            ))}
          </tr>
        </thead>
        <tbody>
          {rest.map((row, i) => (
            <tr key={i} className="odd:bg-foreground/[0.03]">
              {row.map((cell, j) => (
                <td key={j} className="whitespace-nowrap px-2.5 py-1">{cell}</td>
              ))}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}

/** Preview cards for workspace files linked from a message body. */
export function MessagePreviews({ content, own }: { content: string; own: boolean }) {
  const refs = extractPreviews(content);
  if (!refs.length) return null;
  return (
    <div className="flex w-full min-w-0 flex-col">
      {refs.map(ref => (
        <PreviewCard
          key={`${ref.roomId}:${ref.path}`}
          name={ref.name}
          own={own}
          loadBlob={() => groupchatApi.previewBlob(ref.roomId, ref.path)}
        />
      ))}
    </div>
  );
}
