import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useTranslation } from "react-i18next";
import { MarkdownText } from "@/components/MarkdownText";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogTitle } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import {
  AttachIcon, ChevronLeft, Copy, Download, File as FileIcon, LogOut, MoreHorizontal,
  Quote, SearchIcon, Sparkle, Trash2, VoiceIcon, X,
} from "@/icons";
import {
  groupchatApi, subscribeGroupchatEvents, GroupchatError,
  type GcEvent, type GcMessage, type GcRoom, type GcUser,
} from "@/lib/groupchat-api";
import { cn } from "@/lib/utils";
import { AGENT_USER_ID, Avatar, formatBytes, formatClock, formatDivider } from "./shared";

type LocalMessage = GcMessage & { pending?: boolean; failed?: boolean };
const REACTION_EMOJIS = ["👍", "❤️", "😂", "🎉", "👀", "🙏"];
const MAX_FILE_BYTES = 10 * 1024 * 1024;

function newClientMsgId(): string {
  return typeof crypto !== "undefined" && "randomUUID" in crypto
    ? crypto.randomUUID()
    : `${Date.now()}-${Math.random().toString(36).slice(2)}`;
}

/** Render @mentions highlighted; everything else is plain text. */
function MentionText({ content }: { content: string }) {
  const parts = content.split(/(@[\w.-]+)/g);
  return (
    <span className="whitespace-pre-wrap break-words">
      {parts.map((part, i) =>
        part.startsWith("@") && part.length > 1
          ? <span key={i} className="gc-mention">{part}</span>
          : <span key={i}>{part}</span>)}
    </span>
  );
}

function FileAttachment({ message, own }: { message: GcMessage; own: boolean }) {
  const file = message.file;
  const [url, setUrl] = useState<string | null>(null);
  const [error, setError] = useState(false);
  const isImage = file?.mime.startsWith("image/");
  const isAudio = file?.mime.startsWith("audio/");
  useEffect(() => {
    if (!file || (!isImage && !isAudio)) return;
    let objectUrl: string | null = null;
    let cancelled = false;
    groupchatApi.fileBlob(file.id)
      .then(blob => {
        if (cancelled) return;
        objectUrl = URL.createObjectURL(blob);
        setUrl(objectUrl);
      })
      .catch(() => { if (!cancelled) setError(true); });
    return () => {
      cancelled = true;
      if (objectUrl) URL.revokeObjectURL(objectUrl);
    };
  }, [file, isImage, isAudio]);
  if (!file) return null;
  if (isImage && url && !error) {
    return (
      <button type="button" className="block" onClick={() => window.open(url, "_blank", "noopener")}>
        <img src={url} alt={file.name} className="max-h-64 max-w-full rounded-control object-contain" />
      </button>
    );
  }
  if (isAudio && url && !error) {
    return <audio controls src={url} className="h-10 max-w-full" preload="metadata" />;
  }
  const download = async () => {
    try {
      const blob = await groupchatApi.fileBlob(file.id);
      const objectUrl = URL.createObjectURL(blob);
      const a = document.createElement("a");
      a.href = objectUrl;
      a.download = file.name;
      a.click();
      setTimeout(() => URL.revokeObjectURL(objectUrl), 4000);
    } catch { setError(true); }
  };
  return (
    <button
      type="button"
      onClick={() => void download()}
      className={cn(
        "flex max-w-full items-center gap-2.5 rounded-control px-2.5 py-2 text-start",
        own ? "bg-white/15 hover:bg-white/25" : "bg-foreground/[0.05] hover:bg-foreground/[0.09]",
      )}
    >
      <FileIcon className="h-5 w-5 shrink-0 opacity-80" />
      <span className="min-w-0">
        <span className="block truncate text-ui-label">{file.name}</span>
        <span className="block text-ui-micro opacity-70">{formatBytes(file.size)}{error ? " !" : ""}</span>
      </span>
      <Download className="h-4 w-4 shrink-0 opacity-70" />
    </button>
  );
}

interface RoomProps {
  room: GcRoom;
  me: GcUser;
  onBack: () => void;
  onRoomsChanged: () => void;
  onLeft: () => void;
}

export function GroupChatRoom({ room, me, onBack, onRoomsChanged, onLeft }: RoomProps) {
  const { t } = useTranslation();
  const [messages, setMessages] = useState<LocalMessage[]>([]);
  const [loading, setLoading] = useState(true);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [hasEarlier, setHasEarlier] = useState(false);
  const [connected, setConnected] = useState(true);
  const [draft, setDraft] = useState("");
  const [replyTo, setReplyTo] = useState<GcMessage | null>(null);
  const [menuFor, setMenuFor] = useState<number | null>(null);
  const [typingNames, setTypingNames] = useState<string[]>([]);
  const [toolHint, setToolHint] = useState<string | null>(null);
  const [searchOpen, setSearchOpen] = useState(false);
  const [settingsOpen, setSettingsOpen] = useState(false);
  const [notice, setNotice] = useState<string | null>(null);
  const [recording, setRecording] = useState(false);
  const scrollRef = useRef<HTMLDivElement>(null);
  const textareaRef = useRef<HTMLTextAreaElement>(null);
  const fileInputRef = useRef<HTMLInputElement>(null);
  const stickBottom = useRef(true);
  const lastTypingSent = useRef(0);
  const recorderRef = useRef<{ recorder: MediaRecorder; chunks: Blob[]; stream: MediaStream } | null>(null);
  const longPressRef = useRef<number | null>(null);
  const roomRef = useRef(room);
  roomRef.current = room;
  const messagesRef = useRef(messages);
  messagesRef.current = messages;

  const isGroup = room.kind === "group";
  const memberById = useMemo(() => new Map(room.members.map(m => [m.id, m])), [room.members]);
  const onlineCount = room.members.filter(m => m.online || m.id === me.id).length;

  const scrollToBottom = useCallback((smooth = false) => {
    const el = scrollRef.current;
    if (el) el.scrollTo({ top: el.scrollHeight, behavior: smooth ? "smooth" : "auto" });
  }, []);

  const upsertMessage = useCallback((incoming: GcMessage) => {
    setMessages(prev => {
      const byClient = incoming.client_msg_id
        ? prev.findIndex(m => m.client_msg_id === incoming.client_msg_id)
        : -1;
      if (byClient >= 0) {
        const next = [...prev];
        next[byClient] = { ...incoming };
        return next;
      }
      const byId = prev.findIndex(m => m.id === incoming.id);
      if (byId >= 0) {
        const next = [...prev];
        next[byId] = { ...prev[byId], ...incoming };
        return next;
      }
      return [...prev, incoming].sort((a, b) => a.id - b.id || a.created_at - b.created_at);
    });
  }, []);

  const markRead = useCallback(() => {
    const last = [...messagesRef.current].reverse().find(m => m.id > 0);
    void groupchatApi.markRead(room.id, last?.id).then(onRoomsChanged).catch(() => {});
  }, [room.id, onRoomsChanged]);

  // Initial load + room SSE with catch-up after reconnect.
  useEffect(() => {
    let cancelled = false;
    setLoading(true);
    groupchatApi.messages(room.id)
      .then(list => {
        if (cancelled) return;
        setMessages(list);
        setHasEarlier(list.length >= 100);
        setLoading(false);
        requestAnimationFrame(() => scrollToBottom());
        void groupchatApi.markRead(room.id, list[list.length - 1]?.id).then(onRoomsChanged).catch(() => {});
      })
      .catch(err => {
        if (cancelled) return;
        setLoading(false);
        setLoadError(err instanceof GroupchatError && err.message !== "network" ? err.message : t("groupchat.loadFailed"));
      });
    const controller = new AbortController();
    subscribeGroupchatEvents(`/api/rooms/${room.id}/events`, (event: GcEvent) => {
      if (event.type === "tool_hint" || event.type === "file_edit") {
        const hint = "content" in event && event.content ? String(event.content) : null;
        if (hint) setToolHint(hint.slice(0, 120));
      } else if (event.type === "message" && "message" in event) {
        if ((event.message as GcMessage).sender_id === AGENT_USER_ID) setToolHint(null);
        upsertMessage(event.message as GcMessage);
        if (document.visibilityState === "visible") {
          void groupchatApi.markRead(room.id, (event.message as GcMessage).id).catch(() => {});
        }
      } else if ((event.type === "recall" || event.type === "reaction") && "message" in event) {
        upsertMessage(event.message as GcMessage);
      } else if (event.type === "typing" && "sender_name" in event) {
        const name = String(event.sender_name);
        if (name !== me.display_name) {
          setTypingNames(prev => (prev.includes(name) ? prev : [...prev, name]));
          window.setTimeout(() => setTypingNames(prev => prev.filter(n => n !== name)), 4000);
        }
      } else if (event.type === "read" && "user_id" in event && "message_id" in event) {
        const reader = Number(event.user_id);
        const upTo = Number(event.message_id);
        if (reader !== me.id) {
          setMessages(prev => prev.map(m =>
            m.sender_id === me.id && m.id <= upTo && !m.read_by.includes(reader)
              ? { ...m, read_by: [...m.read_by, reader], read_count: m.read_count + 1 }
              : m));
        }
      } else if (event.type === "announcement" || event.type === "room_update" || event.type === "member_left") {
        onRoomsChanged();
      }
    }, {
      signal: controller.signal,
      onStatus: setConnected,
      onReconnect: () => {
        const lastId = Math.max(0, ...messagesRef.current.map(m => m.id));
        if (lastId > 0) {
          void groupchatApi.messages(room.id, { after: lastId })
            .then(list => list.forEach(upsertMessage))
            .catch(() => {});
        }
        onRoomsChanged();
      },
    });
    return () => {
      cancelled = true;
      controller.abort();
    };
  }, [room.id]);

  useEffect(() => {
    if (stickBottom.current) scrollToBottom();
  }, [messages, typingNames, scrollToBottom]);

  useEffect(() => {
    const onVisible = () => { if (document.visibilityState === "visible") markRead(); };
    document.addEventListener("visibilitychange", onVisible);
    return () => document.removeEventListener("visibilitychange", onVisible);
  }, [markRead]);

  useEffect(() => {
    if (!notice) return;
    const timer = window.setTimeout(() => setNotice(null), 3000);
    return () => window.clearTimeout(timer);
  }, [notice]);

  const loadEarlier = async () => {
    const first = messages.find(m => m.id > 0);
    if (!first) return;
    const el = scrollRef.current;
    const prevHeight = el?.scrollHeight ?? 0;
    try {
      const list = await groupchatApi.messages(room.id, { before: first.id });
      setHasEarlier(list.length >= 100);
      setMessages(prev => {
        const known = new Set(prev.map(m => m.id));
        return [...list.filter(m => !known.has(m.id)), ...prev];
      });
      requestAnimationFrame(() => {
        if (el) el.scrollTop = el.scrollHeight - prevHeight;
      });
    } catch { setNotice(t("groupchat.loadFailed")); }
  };

  const deliver = useCallback(async (local: LocalMessage) => {
    try {
      const { message } = await groupchatApi.sendMessage(
        room.id, local.content, local.client_msg_id!, local.reply_to?.id ?? null);
      upsertMessage(message);
    } catch {
      setMessages(prev => prev.map(m =>
        m.client_msg_id === local.client_msg_id ? { ...m, pending: false, failed: true } : m));
    }
  }, [room.id, upsertMessage]);

  const send = () => {
    const content = draft.trim();
    if (!content) return;
    const clientMsgId = newClientMsgId();
    const local: LocalMessage = {
      id: -Date.now(), room_id: room.id, sender_id: me.id, sender_name: me.display_name,
      kind: "text", content, created_at: Math.floor(Date.now() / 1000), file: null,
      recalled: false,
      reply_to: replyTo ? { id: replyTo.id, sender_name: replyTo.sender_name, content: replyTo.content.slice(0, 120) } : null,
      reactions: [], mentions: [], client_msg_id: clientMsgId, read_by: [], read_count: 0,
      pending: true,
    };
    stickBottom.current = true;
    setMessages(prev => [...prev, local]);
    setDraft("");
    setReplyTo(null);
    if (textareaRef.current) textareaRef.current.style.height = "auto";
    void deliver(local);
  };

  const uploadFiles = useCallback(async (files: FileList | File[]) => {
    for (const file of Array.from(files)) {
      if (file.size > MAX_FILE_BYTES) {
        setNotice(t("groupchat.fileTooLarge"));
        continue;
      }
      try {
        const { message } = await groupchatApi.uploadFile(room.id, file);
        stickBottom.current = true;
        upsertMessage(message);
      } catch (err) {
        setNotice(err instanceof GroupchatError && err.message !== "network" ? err.message : t("groupchat.uploadFailed"));
      }
    }
  }, [room.id, t, upsertMessage]);

  const toggleRecording = async () => {
    if (recording && recorderRef.current) {
      recorderRef.current.recorder.stop();
      return;
    }
    if (!navigator.mediaDevices?.getUserMedia || typeof MediaRecorder === "undefined") {
      setNotice(t("groupchat.voiceUnsupported"));
      return;
    }
    try {
      const stream = await navigator.mediaDevices.getUserMedia({ audio: true });
      const recorder = new MediaRecorder(stream);
      const chunks: Blob[] = [];
      recorder.ondataavailable = e => { if (e.data.size) chunks.push(e.data); };
      recorder.onstop = () => {
        stream.getTracks().forEach(track => track.stop());
        setRecording(false);
        recorderRef.current = null;
        const blob = new Blob(chunks, { type: recorder.mimeType || "audio/webm" });
        if (blob.size > 0) {
          const ext = (recorder.mimeType || "audio/webm").includes("mp4") ? "m4a" : "webm";
          void uploadFiles([new File([blob], `voice-${Date.now()}.${ext}`, { type: blob.type })]);
        }
      };
      recorderRef.current = { recorder, chunks, stream };
      recorder.start();
      setRecording(true);
    } catch {
      setNotice(t("groupchat.voiceUnsupported"));
    }
  };

  const onDraftChange = (value: string) => {
    setDraft(value);
    const el = textareaRef.current;
    if (el) {
      el.style.height = "auto";
      el.style.height = `${Math.min(el.scrollHeight, 132)}px`;
    }
    const now = Date.now();
    if (value && now - lastTypingSent.current > 2500) {
      lastTypingSent.current = now;
      void groupchatApi.typing(room.id).catch(() => {});
    }
  };

  const mentionQuery = useMemo(() => {
    const match = draft.match(/@([\w.-]*)$/);
    return match ? match[1].toLowerCase() : null;
  }, [draft]);
  const mentionCandidates = useMemo(() => {
    if (mentionQuery === null) return [];
    const people = room.members
      .filter(m => m.id !== me.id && (m.username.toLowerCase().startsWith(mentionQuery) || m.display_name.toLowerCase().includes(mentionQuery)))
      .map(m => ({ username: m.username, label: m.display_name }));
    if ("daisy".startsWith(mentionQuery)) people.unshift({ username: "daisy", label: "daisy" });
    return people.slice(0, 6);
  }, [mentionQuery, room.members, me.id]);

  const insertMention = (username: string) => {
    setDraft(prev => prev.replace(/@([\w.-]*)$/, `@${username} `));
    textareaRef.current?.focus();
  };

  const react = async (message: GcMessage, emoji: string) => {
    setMenuFor(null);
    try {
      const { message: updated } = await groupchatApi.react(message.id, emoji);
      upsertMessage(updated);
    } catch { /* SSE will reconcile */ }
  };

  const recall = async (message: GcMessage) => {
    setMenuFor(null);
    try {
      const { message: updated } = await groupchatApi.recall(message.id);
      upsertMessage(updated);
    } catch (err) {
      setNotice(err instanceof GroupchatError ? err.message : t("groupchat.loadFailed"));
    }
  };

  const jumpToMessage = (id: number) => {
    const el = scrollRef.current?.querySelector(`[data-msg-id="${id}"]`);
    if (!el) return;
    el.scrollIntoView({ block: "center", behavior: "smooth" });
    el.classList.remove("gc-flash");
    requestAnimationFrame(() => el.classList.add("gc-flash"));
  };

  // Read state is shown once, under the last own message; the time
  // dividers above carry the timestamps, so bubbles stay quiet.
  const lastOwnIndex = messages.reduce(
    (acc, m, i) => (m.sender_id === me.id && !m.failed ? i : acc), -1);

  const subtitle = room.kind === "private_agent"
    ? t("groupchat.privateAgent")
    : isGroup
      ? `${t("groupchat.members", { count: room.members.length })} (${onlineCount} ${t("groupchat.online")})`
      : (room.members.find(m => m.id !== me.id)?.online ? t("groupchat.online") : t("groupchat.offline"));

  return (
    <section
      className="flex h-full min-h-0 min-w-0 flex-1 flex-col"
      onDragOver={e => e.preventDefault()}
      onDrop={e => {
        e.preventDefault();
        if (e.dataTransfer.files.length) void uploadFiles(e.dataTransfer.files);
      }}
    >
      <header className="flex shrink-0 items-center gap-2 border-b border-border/60 px-3 py-2.5 md:px-4">
        <Button type="button" variant="ghost" size="icon" className="h-8 w-8 md:hidden"
          aria-label={t("groupchat.back")} onClick={onBack}>
          <ChevronLeft className="h-[1.125rem] w-[1.125rem]" />
        </Button>
        <div className="min-w-0 flex-1">
          <h2 className="truncate text-ui-heading">{room.title}</h2>
          <p className="truncate text-ui-micro text-muted-foreground" role={connected ? undefined : "status"}>{connected ? subtitle : t("groupchat.connectionLost")}</p>
        </div>
        <Button type="button" variant="ghost" size="icon" className="h-8 w-8"
          aria-label={t("groupchat.searchMessages")} onClick={() => setSearchOpen(true)}>
          <SearchIcon className="h-4 w-4" />
        </Button>
        <Button type="button" variant="ghost" size="icon" className="h-8 w-8"
          aria-label={t("groupchat.groupSettings")} onClick={() => setSettingsOpen(true)}>
          <MoreHorizontal className="h-[1.125rem] w-[1.125rem]" />
        </Button>
      </header>

      {room.announcement && (
        <div className="shrink-0 border-b border-border/50 bg-[var(--style-message,hsl(var(--secondary)))]/60 px-4 py-2 text-ui-label">
          <span className="font-semibold">{t("groupchat.announcement")}：</span>
          <span className="whitespace-pre-wrap break-words">{room.announcement}</span>
        </div>
      )}

      <div
        ref={scrollRef}
        className="min-h-0 flex-1 overflow-y-auto overscroll-contain px-3 py-3 md:px-5"
        onScroll={e => {
          const el = e.currentTarget;
          stickBottom.current = el.scrollHeight - el.scrollTop - el.clientHeight < 120;
        }}
        onClick={() => setMenuFor(null)}
      >
        <div className="mx-auto flex max-w-3xl flex-col gap-1">
          {hasEarlier && !loading && (
            <Button type="button" variant="ghost" size="sm" className="mx-auto mb-2" onClick={() => void loadEarlier()}>
              {t("groupchat.loadEarlier")}
            </Button>
          )}
          {loading && <p className="py-10 text-center text-ui-label text-muted-foreground">…</p>}
          {loadError && (
            <div className="py-10 text-center">
              <p role="alert" className="text-ui-body text-destructive">{loadError}</p>
            </div>
          )}
          {!loading && !loadError && messages.length === 0 && (
            <div className="flex flex-col items-center gap-3 py-14 text-center">
              <img src="/brand/daisy_mark.svg" alt="" className="h-14 w-14 opacity-90" draggable={false} />
              <p className="text-ui-body text-muted-foreground">{t("groupchat.emptyRoom")}</p>
              <div className="flex flex-wrap justify-center gap-2">
                {[t("groupchat.suggestCapabilities"), t("groupchat.suggestWebpage")].map(text => (
                  <button key={text} type="button"
                    className="rounded-full border border-border/70 bg-card px-3.5 py-1.5 text-ui-label hover:bg-accent"
                    onClick={() => {
                      setDraft(room.kind === "group" ? `@daisy ${text}` : text);
                      textareaRef.current?.focus();
                    }}>
                    {text}
                  </button>
                ))}
              </div>
            </div>
          )}
          {messages.map((message, index) => {
            const own = message.sender_id === me.id;
            const daisy = message.sender_id === AGENT_USER_ID;
            const prev = messages[index - 1];
            const showDivider = !prev || message.created_at - prev.created_at > 600
              || new Date(message.created_at * 1000).toDateString() !== new Date(prev.created_at * 1000).toDateString();
            const grouped = prev && prev.sender_id === message.sender_id && !showDivider;
            const member = memberById.get(message.sender_id);
            const canRecall = own && !message.recalled && message.id > 0
              && Date.now() / 1000 - message.created_at < 120;
            return (
              <div key={message.client_msg_id ?? message.id}>
                {showDivider && (
                  <p className="py-2.5 text-center text-ui-micro text-muted-foreground">
                    {formatDivider(message.created_at, t("groupchat.today"), t("groupchat.yesterday"))}
                  </p>
                )}
                <div
                  data-msg-id={message.id}
                  className={cn("group/msg relative flex gap-2 rounded-panel px-1 py-0.5", own ? "flex-row-reverse" : "flex-row", grouped ? "mt-0" : "mt-2")}
                  onContextMenu={e => {
                    if (message.id > 0 && !message.recalled) {
                      e.preventDefault();
                      setMenuFor(message.id);
                    }
                  }}
                  onTouchStart={() => {
                    if (message.id <= 0 || message.recalled) return;
                    longPressRef.current = window.setTimeout(() => setMenuFor(message.id), 450);
                  }}
                  onTouchEnd={() => { if (longPressRef.current) window.clearTimeout(longPressRef.current); }}
                  onTouchMove={() => { if (longPressRef.current) window.clearTimeout(longPressRef.current); }}
                >
                  {!own && (
                    <div className="w-9 shrink-0">
                      {!grouped && <Avatar name={message.sender_name} color={member?.color} daisy={daisy} />}
                    </div>
                  )}
                  <div className={cn("flex min-w-0 max-w-[82%] flex-col sm:max-w-[72%]", own ? "items-end" : "items-start")}>
                    {!own && !grouped && (isGroup || daisy) && (
                      <p className="mb-0.5 px-1 text-ui-micro text-muted-foreground">
                        {message.sender_name}
                        {member?.role === "owner" && <span className="ms-1.5 rounded-full bg-foreground/[0.07] px-1.5 py-px">{t("groupchat.owner")}</span>}
                      </p>
                    )}
                    <div
                      className={cn(
                        "relative rounded-[1.125rem] px-3.5 py-2 text-ui-body leading-relaxed",
                        own ? "gc-bubble-own rounded-br-md"
                          : message.kind === "error" ? "gc-bubble-error rounded-bl-md"
                            : daisy ? "gc-bubble-daisy rounded-bl-md" : "gc-bubble-peer rounded-bl-md",
                        message.pending && "opacity-70",
                      )}
                    >
                      {message.reply_to && !message.recalled && (
                        <button
                          type="button"
                          onClick={() => jumpToMessage(message.reply_to!.id)}
                          className={cn(
                            "mb-1.5 block max-w-full truncate rounded-control border-s-2 px-2 py-1 text-start text-ui-micro",
                            own ? "border-white/60 bg-white/15" : "border-border bg-foreground/[0.05]",
                          )}
                        >
                          {message.reply_to.sender_name}：{message.reply_to.content}
                        </button>
                      )}
                      {message.recalled ? (
                        <span className="italic opacity-70">{t("groupchat.recalled")}</span>
                      ) : message.file ? (
                        <div className="flex flex-col gap-1.5">
                          <FileAttachment message={message} own={own} />
                          {message.kind !== "file" && <MentionText content={message.content} />}
                        </div>
                      ) : daisy ? (
                        <MarkdownText className="!text-ui-body">{message.content}</MarkdownText>
                      ) : (
                        <MentionText content={message.content} />
                      )}
                    </div>
                    {message.reactions.length > 0 && (
                      <div className="mt-1 flex flex-wrap gap-1 px-1">
                        {message.reactions.map(reaction => (
                          <button
                            key={reaction.emoji}
                            type="button"
                            onClick={() => void react(message, reaction.emoji)}
                            className={cn(
                              "rounded-full border px-2 py-0.5 text-ui-micro",
                              reaction.users.includes(me.id)
                                ? "border-[var(--style-accent,#1A5FAF)] bg-[var(--style-accent,#1A5FAF)]/10"
                                : "border-border/70 bg-card hover:bg-accent",
                            )}
                          >
                            {reaction.emoji} {reaction.count}
                          </button>
                        ))}
                      </div>
                    )}
                    {((own && index === lastOwnIndex && !message.pending && message.id > 0)
                      || message.failed) && (
                    <p className="px-1 pt-0.5 text-ui-micro text-muted-foreground">
                      {own && index === lastOwnIndex && !message.pending && !message.failed && message.id > 0 && (
                        <span>
                          {message.read_count > 0
                            ? t("groupchat.readCount", { count: message.read_count })
                            : t("groupchat.unread")}
                        </span>
                      )}
                      {message.failed && (
                        <button type="button" className="ms-1.5 font-medium text-destructive"
                          onClick={() => {
                            setMessages(prev => prev.map(m =>
                              m.client_msg_id === message.client_msg_id ? { ...m, failed: false, pending: true } : m));
                            void deliver(message);
                          }}>
                          {t("groupchat.sendFailed")}
                        </button>
                      )}
                    </p>
                    )}
                  </div>
                  {message.id > 0 && !message.recalled && (
                    <div className={cn(
                      "absolute -top-3 z-10 hidden items-center gap-0.5 rounded-full border border-border/70 bg-popover px-1 py-0.5 shadow-md group-hover/msg:flex",
                      own ? "end-2" : "start-12",
                      menuFor === message.id && "!flex",
                    )}>
                      {REACTION_EMOJIS.slice(0, 4).map(emoji => (
                        <button key={emoji} type="button" aria-label={`${t("groupchat.react")} ${emoji}`}
                          className="rounded-full px-1 text-sm hover:bg-accent"
                          onClick={e => { e.stopPropagation(); void react(message, emoji); }}>
                          {emoji}
                        </button>
                      ))}
                      <button type="button" aria-label={t("groupchat.reply")} title={t("groupchat.reply")}
                        className="rounded-full p-1 hover:bg-accent"
                        onClick={e => { e.stopPropagation(); setReplyTo(message); setMenuFor(null); textareaRef.current?.focus(); }}>
                        <Quote className="h-3.5 w-3.5" />
                      </button>
                      <button type="button" aria-label={t("groupchat.copy")} title={t("groupchat.copy")}
                        className="rounded-full p-1 hover:bg-accent"
                        onClick={e => {
                          e.stopPropagation();
                          void navigator.clipboard?.writeText(message.content).then(() => setNotice(t("groupchat.copied")));
                          setMenuFor(null);
                        }}>
                        <Copy className="h-3.5 w-3.5" />
                      </button>
                      {canRecall && (
                        <button type="button" aria-label={t("groupchat.recall")} title={t("groupchat.recall")}
                          className="rounded-full p-1 text-destructive hover:bg-accent"
                          onClick={e => { e.stopPropagation(); void recall(message); }}>
                          <Trash2 className="h-3.5 w-3.5" />
                        </button>
                      )}
                    </div>
                  )}
                </div>
              </div>
            );
          })}
          {typingNames.length > 0 && (
            <p className="flex items-center gap-1.5 px-2 pt-2 text-ui-micro text-muted-foreground" role="status">
              {typingNames.includes("daisy") && typingNames.length === 1
                ? t("groupchat.daisyTyping")
                : t("groupchat.typing", { name: typingNames.join("、") })}
              {toolHint && typingNames.includes("daisy") && (
                <span className="min-w-0 truncate opacity-80">· {toolHint}</span>
              )}
              <span aria-hidden className="flex gap-0.5">
                <span className="gc-typing-dot h-1 w-1 rounded-full bg-current" />
                <span className="gc-typing-dot h-1 w-1 rounded-full bg-current" />
                <span className="gc-typing-dot h-1 w-1 rounded-full bg-current" />
              </span>
            </p>
          )}
        </div>
      </div>

      {notice && (
        <div role="status" className="shrink-0 px-4 py-1 text-center text-ui-micro text-muted-foreground">{notice}</div>
      )}

      <div className="shrink-0 px-3 pb-[max(0.75rem,env(safe-area-inset-bottom))] pt-1.5 md:px-5">
        <div className="relative mx-auto max-w-3xl">
          {mentionCandidates.length > 0 && (
            <div className="absolute bottom-full start-0 z-20 mb-2 w-56 overflow-hidden rounded-panel border border-border/70 bg-popover shadow-lg">
              {mentionCandidates.map(candidate => (
                <button key={candidate.username} type="button"
                  className="flex w-full items-center gap-2 px-3 py-2 text-start text-ui-label hover:bg-accent"
                  onClick={() => insertMention(candidate.username)}>
                  {candidate.username === "daisy"
                    ? <Avatar name="daisy" daisy size="sm" />
                    : <Avatar name={candidate.label} size="sm" color={room.members.find(m => m.username === candidate.username)?.color} />}
                  <span className="min-w-0">
                    <span className="block truncate">{candidate.label}</span>
                    <span className="block truncate text-ui-micro text-muted-foreground">@{candidate.username}</span>
                  </span>
                </button>
              ))}
            </div>
          )}
          {replyTo && (
            <div className="mb-1.5 flex items-center gap-2 rounded-control bg-foreground/[0.05] px-3 py-1.5 text-ui-micro">
              <span className="min-w-0 flex-1 truncate">
                {t("groupchat.replyingTo", { name: replyTo.sender_name })}：{replyTo.content}
              </span>
              <button type="button" aria-label={t("groupchat.cancel")} onClick={() => setReplyTo(null)}>
                <X className="h-3.5 w-3.5" />
              </button>
            </div>
          )}
          <div className="thread-composer-surface flex items-end gap-1 rounded-[1.375rem] border border-border/70 bg-card px-2 py-1.5 shadow-sm focus-within:border-[var(--style-accent,#1A5FAF)]/60">
            <input
              ref={fileInputRef}
              type="file"
              multiple
              className="hidden"
              onChange={e => {
                if (e.target.files?.length) void uploadFiles(e.target.files);
                e.target.value = "";
              }}
            />
            <Button type="button" variant="ghost" size="icon" className="h-9 w-9 shrink-0 rounded-full"
              aria-label={t("groupchat.attach")} onClick={() => fileInputRef.current?.click()}>
              <AttachIcon className="h-[1.125rem] w-[1.125rem]" />
            </Button>
            {room.kind !== "private_agent" && (
              <Button type="button" variant="ghost" size="icon" className="h-9 w-9 shrink-0 rounded-full"
                aria-label={t("groupchat.mentionDaisy")} title={t("groupchat.mentionDaisy")}
                onClick={() => {
                  setDraft(prev => (prev.includes("@daisy") ? prev : `@daisy ${prev}`));
                  textareaRef.current?.focus();
                }}>
                <Sparkle className="h-[1.125rem] w-[1.125rem]" />
              </Button>
            )}
            <textarea
              ref={textareaRef}
              value={draft}
              rows={1}
              placeholder={t("groupchat.messagePlaceholder")}
              aria-label={t("groupchat.messagePlaceholder")}
              className="max-h-[132px] min-w-0 flex-1 resize-none bg-transparent px-1 py-2 text-composer outline-none placeholder:text-muted-foreground"
              onChange={e => onDraftChange(e.target.value)}
              onKeyDown={e => {
                if (e.key === "Enter" && !e.shiftKey && !e.nativeEvent.isComposing) {
                  e.preventDefault();
                  send();
                }
              }}
              onPaste={e => {
                const files = Array.from(e.clipboardData.files);
                if (files.length) {
                  e.preventDefault();
                  void uploadFiles(files);
                }
              }}
            />
            {draft.trim() ? (
              <Button type="button" size="sm" className="mb-0.5 shrink-0 rounded-full px-4" onClick={send}>
                {t("groupchat.send")}
              </Button>
            ) : (
              <Button type="button" variant={recording ? "destructive" : "ghost"} size="icon"
                className="h-9 w-9 shrink-0 rounded-full"
                aria-label={recording ? t("groupchat.tapToStopAndSend") : t("groupchat.voiceMessage")}
                title={recording ? t("groupchat.tapToStopAndSend") : t("groupchat.voiceMessage")}
                onClick={() => void toggleRecording()}>
                <VoiceIcon className="h-[1.125rem] w-[1.125rem]" />
              </Button>
            )}
          </div>
        </div>
      </div>

      {searchOpen && (
        <SearchDialog roomId={room.id} onClose={() => setSearchOpen(false)}
          onPick={id => { setSearchOpen(false); jumpToMessage(id); }} />
      )}
      {settingsOpen && (
        <RoomSettingsDialog
          room={roomRef.current}
          me={me}
          onClose={() => setSettingsOpen(false)}
          onChanged={onRoomsChanged}
          onLeft={() => { setSettingsOpen(false); onLeft(); }}
          setNotice={setNotice}
        />
      )}
    </section>
  );
}

function SearchDialog({ roomId, onClose, onPick }: {
  roomId: number;
  onClose: () => void;
  onPick: (messageId: number) => void;
}) {
  const { t } = useTranslation();
  const [query, setQuery] = useState("");
  const [results, setResults] = useState<GcMessage[] | null>(null);
  useEffect(() => {
    const q = query.trim();
    if (!q) {
      setResults(null);
      return;
    }
    const timer = window.setTimeout(() => {
      void groupchatApi.search(roomId, q).then(setResults).catch(() => setResults([]));
    }, 300);
    return () => window.clearTimeout(timer);
  }, [query, roomId]);
  return (
    <Dialog open onOpenChange={open => { if (!open) onClose(); }}>
      <DialogContent className="max-w-md">
        <DialogTitle>{t("groupchat.searchMessages")}</DialogTitle>
        <Input autoFocus value={query} onChange={e => setQuery(e.target.value)}
          placeholder={t("groupchat.searchPlaceholder")} aria-label={t("groupchat.searchPlaceholder")} />
        <div className="max-h-[50dvh] overflow-y-auto">
          {results !== null && results.length === 0 && (
            <p className="py-6 text-center text-ui-label text-muted-foreground">{t("groupchat.noResults")}</p>
          )}
          {results?.map(message => (
            <button key={message.id} type="button" onClick={() => onPick(message.id)}
              className="block w-full rounded-control px-3 py-2 text-start hover:bg-accent">
              <span className="flex items-baseline justify-between gap-2">
                <span className="text-ui-label font-medium">{message.sender_name}</span>
                <span className="text-ui-micro text-muted-foreground">{formatClock(message.created_at)}</span>
              </span>
              <span className="mt-0.5 line-clamp-2 block text-ui-label text-muted-foreground">{message.content}</span>
            </button>
          ))}
        </div>
      </DialogContent>
    </Dialog>
  );
}

function RoomSettingsDialog({ room, me, onClose, onChanged, onLeft, setNotice }: {
  room: GcRoom;
  me: GcUser;
  onClose: () => void;
  onChanged: () => void;
  onLeft: () => void;
  setNotice: (notice: string) => void;
}) {
  const { t } = useTranslation();
  const [title, setTitle] = useState(room.title);
  const [announcement, setAnnouncement] = useState(room.announcement);
  const [inviteCode, setInviteCode] = useState<string | null>(null);
  const [confirmLeave, setConfirmLeave] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const isOwner = room.my_role === "owner";
  const isGroup = room.kind === "group";

  const run = async (action: () => Promise<unknown>) => {
    setError(null);
    try {
      await action();
      onChanged();
    } catch (err) {
      setError(err instanceof GroupchatError && err.message !== "network" ? err.message : t("groupchat.loadFailed"));
    }
  };

  return (
    <Dialog open onOpenChange={open => { if (!open) onClose(); }}>
      <DialogContent className="max-h-[85dvh] max-w-md overflow-y-auto">
        <DialogTitle>{isGroup ? t("groupchat.groupSettings") : room.title}</DialogTitle>
        {error && <p role="alert" className="text-ui-label text-destructive">{error}</p>}

        {isGroup && isOwner && (
          <div className="flex flex-col gap-3">
            <label className="flex flex-col gap-1 text-ui-label">
              {t("groupchat.renameGroup")}
              <span className="flex gap-2">
                <Input value={title} onChange={e => setTitle(e.target.value)} maxLength={60} />
                <Button type="button" size="sm" className="shrink-0 self-center"
                  disabled={!title.trim() || title.trim() === room.title}
                  onClick={() => void run(() => groupchatApi.rename(room.id, title.trim()))}>
                  {t("groupchat.confirm")}
                </Button>
              </span>
            </label>
            <label className="flex flex-col gap-1 text-ui-label">
              {t("groupchat.editAnnouncement")}
              <textarea
                value={announcement}
                onChange={e => setAnnouncement(e.target.value)}
                maxLength={500}
                rows={3}
                placeholder={t("groupchat.announcementPlaceholder")}
                className="resize-none rounded-control border border-border bg-transparent px-3 py-2 text-ui-body outline-none focus:border-[var(--style-accent,#1A5FAF)]/60"
              />
              <Button type="button" size="sm" className="self-end"
                disabled={announcement.trim() === room.announcement}
                onClick={() => void run(() => groupchatApi.setAnnouncement(room.id, announcement.trim()))}>
                {t("groupchat.confirm")}
              </Button>
            </label>
          </div>
        )}

        {isGroup && (
          <div className="flex flex-col gap-1.5">
            <p className="text-ui-label font-medium">{t("groupchat.invite")}</p>
            {inviteCode ? (
              <div className="flex items-center gap-2">
                <code className="min-w-0 flex-1 truncate rounded-control bg-foreground/[0.06] px-3 py-2 text-ui-body">{inviteCode}</code>
                <Button type="button" size="sm" variant="outline"
                  onClick={() => {
                    void navigator.clipboard?.writeText(
                      `${window.location.origin}/#/groupchat 邀请码：${inviteCode}（7 天内有效）`,
                    ).then(() => setNotice(t("groupchat.inviteCopied")));
                  }}>
                  <Copy className="me-1.5 h-3.5 w-3.5" />{t("groupchat.copy")}
                </Button>
              </div>
            ) : (
              <Button type="button" size="sm" variant="outline" className="self-start"
                onClick={() => void run(async () => {
                  const { code } = await groupchatApi.invite(room.id);
                  setInviteCode(code);
                })}>
                {t("groupchat.invite")}
              </Button>
            )}
            <p className="text-ui-micro text-muted-foreground">{t("groupchat.inviteHint")}</p>
          </div>
        )}

        <div className="flex flex-col gap-1">
          <p className="text-ui-label font-medium">{t("groupchat.members", { count: room.members.length })}</p>
          {room.members.map(member => (
            <div key={member.id} className="flex items-center gap-2.5 rounded-control px-2 py-1.5 hover:bg-accent/60">
              <span className="relative">
                <Avatar name={member.display_name} color={member.color} size="sm" />
                <span aria-hidden className={cn(
                  "absolute -bottom-0.5 -end-0.5 h-2.5 w-2.5 rounded-full border-2 border-card",
                  member.online || member.id === me.id ? "bg-emerald-500" : "bg-muted-foreground/40",
                )} />
              </span>
              <span className="min-w-0 flex-1">
                <span className="block truncate text-ui-label">
                  {member.display_name}
                  {member.id === me.id && <span className="text-muted-foreground">（{t("groupchat.you")}）</span>}
                </span>
                <span className="block truncate text-ui-micro text-muted-foreground">@{member.username}</span>
              </span>
              {member.role === "owner" && (
                <span className="rounded-full bg-foreground/[0.07] px-2 py-0.5 text-ui-micro">{t("groupchat.owner")}</span>
              )}
              {isGroup && isOwner && member.id !== me.id && (
                <>
                  <Button type="button" size="sm" variant="ghost" className="h-7 px-2 text-ui-micro"
                    onClick={() => void run(() => groupchatApi.transfer(room.id, member.id))}>
                    {t("groupchat.transfer")}
                  </Button>
                  <Button type="button" size="sm" variant="ghost" className="h-7 px-2 text-ui-micro text-destructive"
                    onClick={() => void run(() => groupchatApi.kick(room.id, member.id))}>
                    {t("groupchat.kick")}
                  </Button>
                </>
              )}
            </div>
          ))}
        </div>

        {isGroup && (
          confirmLeave ? (
            <div className="flex items-center gap-2">
              <p className="flex-1 text-ui-label">{t("groupchat.leaveConfirm")}</p>
              <Button type="button" size="sm" variant="ghost" onClick={() => setConfirmLeave(false)}>
                {t("groupchat.cancel")}
              </Button>
              <Button type="button" size="sm" variant="destructive"
                onClick={() => void run(async () => {
                  await groupchatApi.leave(room.id);
                  onLeft();
                })}>
                {t("groupchat.leaveGroup")}
              </Button>
            </div>
          ) : (
            <Button type="button" variant="ghost" className="justify-start text-destructive"
              onClick={() => setConfirmLeave(true)}>
              <LogOut className="me-2 h-4 w-4" />{t("groupchat.leaveGroup")}
            </Button>
          )
        )}
      </DialogContent>
    </Dialog>
  );
}
