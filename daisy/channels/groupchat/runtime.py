"""GroupChat channel runtime.

Replaces the standalone ``groupchat/app.py`` demo service: the HTTP API and
SSE push now run inside the gateway process as a normal channel plugin, and
agent turns go through the message bus (``_handle_message`` inbound,
``send``/``send_delta`` outbound) instead of a WebSocket client + token.

The HTTP API surface (routes, JSON field names, SSE event shapes) matches
the demo service so existing clients keep working, with two additions:
login/register responses also carry a ``token`` field and every endpoint
accepts ``Authorization: Bearer <token>`` (cookie auth still works), and
file upload additionally accepts ``multipart/form-data``.
"""

from __future__ import annotations

import asyncio
import json
import mimetypes
import re
from dataclasses import replace
from pathlib import Path
from typing import Any, cast
from urllib.parse import quote

from aiohttp import BodyPartReader, web
from pydantic import computed_field, field_validator

from daisy.bus.events import OutboundMessage
from daisy.bus.outbound_events import (
    ProgressEvent,
    StreamDeltaEvent,
    StreamedResponseEvent,
    StreamEndEvent,
    TurnFailureNotice,
)
from daisy.bus.queue import MessageBus
from daisy.channels.base import BaseChannel
from daisy.channels.groupchat.store import (
    AGENT_NAME,
    AGENT_USER_ID,
    SESSION_TTL_SECONDS,
    GroupChatStore,
    StoreError,
)
from daisy.config_base import Base

_DEFAULT_DB_PATH = "~/.daisy/groupchat/groupchat.db"
_DEFAULT_WORKSPACE_ROOT = "~/.daisy/workspace/groupchat-rooms"
_COOKIE_NAME = "gc_session"
_AGENT_MENTION_RE = re.compile(r"@daisy\b", re.I)
_ROOM_CHAT_ID_RE = re.compile(r"room-(\d+)")


class GroupChatConfig(Base):
    """GroupChat channel configuration (``channels.groupchat`` in config)."""

    enabled: bool = False
    host: str = "0.0.0.0"
    port: int = 8766
    db_path: str = _DEFAULT_DB_PATH
    workspace_root: str = _DEFAULT_WORKSPACE_ROOT
    allow_register: bool = True
    max_file_bytes: int = 10 * 1024 * 1024
    streaming: bool = True

    @computed_field  # type: ignore[prop-decorator]
    @property
    def allow_from(self) -> list[str]:
        """GroupChat has its own account system; no allowFrom gate."""
        return ["*"]

    @field_validator("port")
    @classmethod
    def _validate_port(cls, v: int) -> int:
        if not 0 <= v <= 65535:
            raise ValueError("port must be between 0 and 65535")
        return v

    @field_validator("max_file_bytes")
    @classmethod
    def _validate_max_file_bytes(cls, v: int) -> int:
        if v <= 0:
            raise ValueError("max_file_bytes must be > 0")
        return v


def _int_or_zero(value: Any) -> int:
    try:
        return int(value or 0)
    except (TypeError, ValueError):
        return 0


def _room_id_from_chat_id(chat_id: str) -> int | None:
    match = _ROOM_CHAT_ID_RE.fullmatch(str(chat_id or "").strip())
    if match:
        return int(match.group(1))
    return int(chat_id) if str(chat_id).isdigit() else None


class _Hub:
    """In-memory SSE subscribers: per-room queues and per-user queues."""

    def __init__(self) -> None:
        self.room_subs: dict[int, dict[asyncio.Queue[dict[str, Any] | None], int]] = {}
        self.user_subs: dict[int, set[asyncio.Queue[dict[str, Any] | None]]] = {}

    # room level (presence tracked by user_id)
    def subscribe_room(self, room_id: int, user_id: int) -> asyncio.Queue[dict[str, Any] | None]:
        queue: asyncio.Queue[dict[str, Any] | None] = asyncio.Queue(maxsize=200)
        self.room_subs.setdefault(room_id, {})[queue] = user_id
        self.publish_room(
            room_id, {"type": "presence", "user_id": user_id, "online": True}
        )
        return queue

    def unsubscribe_room(self, room_id: int, queue: asyncio.Queue[dict[str, Any] | None], user_id: int) -> None:
        subs = self.room_subs.get(room_id, {})
        subs.pop(queue, None)
        if user_id not in subs.values():
            self.publish_room(
                room_id, {"type": "presence", "user_id": user_id, "online": False}
            )

    def publish_room(self, room_id: int, event: dict[str, Any]) -> None:
        for queue in list(self.room_subs.get(room_id, ())):
            _offer(queue, event)

    def room_online_users(self, room_id: int) -> set[int]:
        return set(self.room_subs.get(room_id, {}).values())

    # user level (room-list updates on every device)
    def subscribe_user(self, user_id: int) -> asyncio.Queue[dict[str, Any] | None]:
        queue: asyncio.Queue[dict[str, Any] | None] = asyncio.Queue(maxsize=200)
        self.user_subs.setdefault(user_id, set()).add(queue)
        return queue

    def unsubscribe_user(self, user_id: int, queue: asyncio.Queue[dict[str, Any] | None]) -> None:
        self.user_subs.get(user_id, set()).discard(queue)

    def publish_user(self, user_id: int, event: dict[str, Any]) -> None:
        for queue in list(self.user_subs.get(user_id, ())):
            _offer(queue, event)

    def user_online(self, user_id: int) -> bool:
        return bool(self.user_subs.get(user_id))

    def close_all(self) -> None:
        for subs in self.room_subs.values():
            for queue in subs:
                _offer(queue, None)
        for queues in self.user_subs.values():
            for queue in queues:
                _offer(queue, None)


def _offer(queue: asyncio.Queue[dict[str, Any] | None], event: dict[str, Any] | None) -> None:
    try:
        queue.put_nowait(event)
    except asyncio.QueueFull:
        pass


class GroupChatChannel(BaseChannel):
    name = "groupchat"
    display_name = "GroupChat"

    @classmethod
    def default_config(cls) -> dict[str, Any]:
        return GroupChatConfig().model_dump(by_alias=True)

    def __init__(self, config: GroupChatConfig | dict[str, Any] | None, bus: MessageBus):
        if config is None:
            config = GroupChatConfig()
        elif isinstance(config, dict):
            config = GroupChatConfig.model_validate(config)
        super().__init__(config, bus)
        self.config: GroupChatConfig = config
        self._store: GroupChatStore | None = None
        self._hub = _Hub()
        self._runner: web.AppRunner | None = None
        self._site: web.TCPSite | None = None
        self._bound_port: int | None = None
        # Uploads not yet shown to the agent, per room: (name, path, mime).
        # Consumed on the next agent trigger so "看刚上传的图" works.
        self._pending_uploads: dict[int, list[tuple[str, Path, str]]] = {}

    # -- config helpers -------------------------------------------------
    @property
    def store(self) -> GroupChatStore:
        if self._store is None:
            self._store = GroupChatStore(Path(self.config.db_path).expanduser())
        return self._store

    @property
    def workspace_root(self) -> Path:
        return Path(self.config.workspace_root).expanduser()

    def room_workspace(self, room_id: int) -> Path:
        path = self.workspace_root / str(room_id)
        path.mkdir(parents=True, exist_ok=True)
        return path

    @property
    def bound_port(self) -> int | None:
        """Actual listening port (differs from config when port=0)."""
        return self._bound_port

    def is_allowed(self, sender_id: str) -> bool:
        # GroupChat has its own account system; anyone who can post in a
        # room (authenticated member, enforced by the HTTP layer) may talk
        # to the agent.  No allowFrom / pairing gate.
        return True

    # -- lifecycle ------------------------------------------------------
    async def start(self) -> None:
        if self._runner is not None:
            return
        _ = self.store  # init DB / run migrations up front
        self.workspace_root.mkdir(parents=True, exist_ok=True)
        app = self._build_app()
        runner = web.AppRunner(app)
        await runner.setup()
        site = web.TCPSite(runner, self.config.host, self.config.port)
        try:
            await site.start()
        except Exception:
            await runner.cleanup()
            raise
        self._runner = runner
        self._site = site
        addresses = runner.addresses
        self._bound_port = addresses[0][1] if addresses else self.config.port
        self._running = True
        self.logger.info(
            "groupchat listening on {}:{} (db={})",
            self.config.host, self._bound_port, self.store.db_path,
        )

    async def stop(self) -> None:
        self._running = False
        self._hub.close_all()  # wake SSE handlers so cleanup doesn't hang
        runner, self._runner = self._runner, None
        self._site = None
        self._bound_port = None
        if runner is not None:
            try:
                await asyncio.wait_for(runner.cleanup(), timeout=5)
            except TimeoutError:
                self.logger.warning("groupchat HTTP cleanup timed out")

    # -- outbound (agent -> room) ----------------------------------------
    async def prepare_reply(
        self, msg: OutboundMessage, *, workspace: Path, media_dir: Path
    ) -> tuple[OutboundMessage, ...]:
        # The manager drops StreamedResponseEvent finals (the text was
        # already streamed), but groupchat must persist the final reply, so
        # turn it back into a plain message before image extraction.
        if isinstance(msg.event, StreamedResponseEvent):
            msg = replace(msg, event=None)
        return await super().prepare_reply(msg, workspace=workspace, media_dir=media_dir)

    async def send(self, msg: OutboundMessage) -> None:
        room_id = _room_id_from_chat_id(msg.chat_id)
        if room_id is None:
            self.logger.warning("groupchat send to unknown chat_id {}", msg.chat_id)
            return
        event = msg.event
        if isinstance(event, ProgressEvent):
            if event.reasoning_delta:
                await self.send_reasoning_delta(
                    msg.chat_id, msg.content, msg.metadata, stream_id=event.stream_id
                )
            elif event.reasoning_end:
                await self.send_reasoning_end(
                    msg.chat_id, msg.metadata, stream_id=event.stream_id
                )
            elif event.reasoning:
                await self.send_reasoning(msg)
            elif event.file_edit_events:
                self._hub.publish_room(room_id, {
                    "type": "file_edit", "room_id": room_id,
                    "sender_name": AGENT_NAME, "edits": event.file_edit_events,
                })
            elif event.tool_hint:
                # Tool hints are transient: SSE only, never persisted.
                self._hub.publish_room(room_id, {
                    "type": "tool_hint", "room_id": room_id,
                    "sender_name": AGENT_NAME,
                    "content": msg.content, "hint": msg.content,
                    "tool_events": event.tool_events,
                })
            else:
                self._hub.publish_room(room_id, {
                    "type": "typing", "room_id": room_id,
                    "sender_name": AGENT_NAME, "content": msg.content,
                })
            return
        if isinstance(event, StreamDeltaEvent):
            await self.send_delta(
                msg.chat_id, msg.content, msg.metadata, stream_id=event.stream_id
            )
            return
        if isinstance(event, StreamEndEvent):
            await self.send_delta(
                msg.chat_id, msg.content, msg.metadata,
                stream_id=event.stream_id, stream_end=True,
                resuming=event.resuming, merge_next=event.merge_next,
            )
            return
        if isinstance(event, TurnFailureNotice):
            text = msg.content or self.format_turn_failure_notice(event, msg)
            stored = await asyncio.to_thread(
                self.store.store_agent_message, room_id, text, kind="error"
            )
            self._broadcast_message(stored, exclude_user_id=AGENT_USER_ID)
            return
        if event is not None and not isinstance(event, StreamedResponseEvent):
            # Lifecycle notices (goal/session/compaction/...) have no chat
            # representation; ignore rather than persisting noise.
            self.logger.debug(
                "groupchat ignoring outbound event {}", type(event).__name__
            )
            return
        # Final reply: persist as a daisy message and broadcast.
        if msg.content and msg.content.strip():
            stored = await asyncio.to_thread(
                self.store.store_agent_message, room_id, msg.content
            )
            self._broadcast_message(stored, exclude_user_id=AGENT_USER_ID)
        for media in msg.media or []:
            await self._store_agent_media(room_id, media)

    async def _store_agent_media(self, room_id: int, media: str) -> None:
        path = Path(media).expanduser()
        if media.startswith(("http://", "https://")) or not path.is_file():
            self.logger.warning("groupchat skipping agent media {}", media)
            return
        try:
            blob = await asyncio.to_thread(path.read_bytes)
        except OSError:
            self.logger.exception("groupchat could not read agent media {}", media)
            return
        mime = mimetypes.guess_type(path.name)[0] or "application/octet-stream"
        stored = await asyncio.to_thread(
            self.store.upload_file,
            {"id": AGENT_USER_ID, "display_name": AGENT_NAME},
            room_id, path.name, mime, blob,
            sender_id=AGENT_USER_ID, sender_name=AGENT_NAME,
        )
        self._sync_upload_to_workspace(room_id, path.name, blob, track=False)
        self._broadcast_message(stored, exclude_user_id=AGENT_USER_ID)

    async def send_delta(
        self,
        chat_id: str,
        delta: str,
        metadata: dict[str, Any] | None = None,
        *,
        stream_id: str | None = None,
        stream_end: bool = False,
        resuming: bool = False,
        merge_next: bool = False,
    ) -> None:
        room_id = _room_id_from_chat_id(chat_id)
        if room_id is None:
            return
        if delta:
            self._hub.publish_room(room_id, {
                "type": "delta", "room_id": room_id, "sender_name": AGENT_NAME,
                "delta": delta, "content": delta, "stream_id": stream_id,
            })
        if stream_end:
            self._hub.publish_room(room_id, {
                "type": "stream_end", "room_id": room_id,
                "sender_name": AGENT_NAME, "stream_id": stream_id,
                "resuming": resuming, "merge_next": merge_next,
            })

    async def send_reasoning_delta(
        self,
        chat_id: str,
        delta: str,
        metadata: dict[str, Any] | None = None,
        *,
        stream_id: str | None = None,
    ) -> None:
        room_id = _room_id_from_chat_id(chat_id)
        if room_id is None or not delta:
            return
        self._hub.publish_room(room_id, {
            "type": "reasoning_delta", "room_id": room_id,
            "sender_name": AGENT_NAME, "delta": delta, "content": delta,
            "stream_id": stream_id,
        })

    async def send_reasoning_end(
        self,
        chat_id: str,
        metadata: dict[str, Any] | None = None,
        *,
        stream_id: str | None = None,
    ) -> None:
        room_id = _room_id_from_chat_id(chat_id)
        if room_id is None:
            return
        self._hub.publish_room(room_id, {
            "type": "reasoning_end", "room_id": room_id,
            "sender_name": AGENT_NAME, "stream_id": stream_id,
        })

    # -- broadcast helpers -----------------------------------------------
    def _notify_members(
        self, room_id: int, event: dict[str, Any], *, exclude: int | None = None
    ) -> None:
        for uid in self.store.member_ids(room_id):
            if uid != exclude:
                self._hub.publish_user(uid, event)

    def _broadcast_message(
        self, message: dict[str, Any], *, exclude_user_id: int | None
    ) -> None:
        room_id = message["room_id"]
        self._hub.publish_room(room_id, {"type": "message", "message": message})
        self._notify_members(
            room_id,
            {"type": "room_message", "room_id": room_id, "message": message},
            exclude=exclude_user_id,
        )

    def _sync_upload_to_workspace(
        self, room_id: int, name: str, blob: bytes, mime: str = "",
        *, track: bool = True,
    ) -> Path | None:
        try:
            uploads = self.room_workspace(room_id) / "uploads"
            uploads.mkdir(parents=True, exist_ok=True)
            safe = Path(name).name[:120] or "file"
            target = uploads / safe
            if target.exists() and target.read_bytes() != blob:
                stem, suffix = Path(safe).stem, Path(safe).suffix
                for i in range(2, 100):
                    candidate = uploads / f"{stem}-{i}{suffix}"
                    if not candidate.exists():
                        target = candidate
                        break
            target.write_bytes(blob)
            if track:
                pending = self._pending_uploads.setdefault(room_id, [])
                pending.append((target.name, target, mime))
                del pending[:-10]
            return target
        except OSError:
            self.logger.exception(
                "groupchat could not sync upload {} to room {} workspace",
                name, room_id,
            )
            return None

    # -- agent trigger (room -> agent) ------------------------------------
    async def _maybe_trigger_agent(
        self, room: dict[str, Any], user: dict[str, Any], content: str,
        message_id: int,
    ) -> bool:
        if room["kind"] != "private_agent" and not _AGENT_MENTION_RE.search(content):
            return False
        clean = _AGENT_MENTION_RE.sub("", content).strip() or "（只 @ 了你，没说具体事）请简短介绍你能在群里帮什么忙，并问对方想做什么。"
        room_id = room["id"]
        workspace = self.room_workspace(room_id)
        label = "私聊" if room["kind"] == "private_agent" else "群聊"
        prompt = (
            f"[{label}「{room['title']}」 room-{room_id}] {user['display_name']} 说：{clean}\n"
            f"你的工作目录是 {workspace}（本房间专属 workspace）。"
            "需要创建、构建、运行、设计文件时都在该目录内操作，"
            "完成后简要说明做了什么、成品文件路径。"
            f"做好的成品（网页/文档/表格/图片/代码等）都要给 Markdown 预览链接：[文件名](/gc-api/api/rooms/{room_id}/preview/<文件名>)，前端会在聊天里直接可视化渲染，不要只给服务器路径或裸文件名。"
            "回复先给结论、简洁自然，不要提 room 编号、工作目录路径等内部细节；"
            "做不到或失败时用人话说明原因和下一步，不要贴报错原文。"
        )
        pending = self._pending_uploads.pop(room_id, [])
        media = [str(p) for _, p, mime in pending if mime.startswith("image/")]
        if pending:
            listing = "、".join(f"uploads/{name}" for name, _, _ in pending)
            prompt += f"\n用户刚上传了文件：{listing}（在工作目录下，可直接读取）。"
            if media:
                prompt += "其中图片已随消息附上，可直接看图。"
        self._hub.publish_room(
            room_id, {"type": "typing", "room_id": room_id, "sender_name": AGENT_NAME}
        )
        try:
            return await self._handle_message(
                sender_id=str(user["id"]),
                chat_id=f"room-{room_id}",
                content=prompt,
                media=media or None,
                session_key=f"groupchat:room-{room_id}",
                is_dm=room["kind"] != "group",
                metadata={
                    "room_id": room_id,
                    "room_kind": room["kind"],
                    "sender_name": user["display_name"],
                    "message_id": message_id,
                    "workspace": str(workspace),
                },
            )
        except Exception:
            self.logger.exception(
                "groupchat failed to publish inbound for room {}", room_id
            )
            return False

    # -- HTTP layer --------------------------------------------------------
    def _build_app(self) -> web.Application:
        app = web.Application(
            middlewares=[self._cors_middleware, self._error_middleware],
            client_max_size=self.config.max_file_bytes + 1024 * 1024,
        )
        r = app.router
        r.add_get("/health", self._health)
        r.add_post("/api/register", self._register)
        r.add_post("/api/login", self._login)
        r.add_post("/api/logout", self._logout)
        r.add_get("/api/me", self._me)
        r.add_post("/api/me/profile", self._update_profile)
        r.add_post("/api/me/avatar", self._upload_avatar)
        r.add_get(r"/api/users/{user_id:\d+}/avatar", self._get_avatar)
        r.add_get("/api/capabilities", self._capabilities)
        r.add_post("/api/capabilities", self._set_capability)
        r.add_get("/api/rooms", self._list_rooms)
        r.add_post("/api/rooms", self._create_room)
        r.add_post("/api/rooms/join", self._join_room)
        r.add_get("/api/users", self._list_users)
        r.add_post("/api/dm", self._open_dm)
        r.add_get("/api/events", self._user_events)
        r.add_get(r"/api/rooms/{room_id:\d+}/messages", self._list_messages)
        r.add_post(r"/api/rooms/{room_id:\d+}/messages", self._post_message)
        r.add_get(r"/api/rooms/{room_id:\d+}/events", self._room_events)
        r.add_post(r"/api/rooms/{room_id:\d+}/files", self._upload_file)
        r.add_get(r"/api/files/{file_id:\d+}", self._download_file)
        r.add_post(r"/api/rooms/{room_id:\d+}/invite", self._create_invite)
        r.add_post(r"/api/rooms/{room_id:\d+}/read", self._room_read)
        r.add_post(r"/api/rooms/{room_id:\d+}/typing", self._room_typing)
        r.add_post(r"/api/rooms/{room_id:\d+}/announcement", self._room_announcement)
        r.add_post(r"/api/rooms/{room_id:\d+}/rename", self._room_rename)
        r.add_post(r"/api/rooms/{room_id:\d+}/kick", self._room_kick)
        r.add_post(r"/api/rooms/{room_id:\d+}/transfer", self._room_transfer)
        r.add_post(r"/api/rooms/{room_id:\d+}/leave", self._room_leave)
        r.add_post(r"/api/messages/{message_id:\d+}/recall", self._message_recall)
        r.add_post(r"/api/messages/{message_id:\d+}/reactions", self._message_reactions)
        r.add_get(r"/api/rooms/{room_id:\d+}/search", self._search_messages)
        r.add_get(
            r"/api/rooms/{room_id:\d+}/preview/{path:.+}", self._preview_file
        )
        return app

    @web.middleware
    async def _cors_middleware(self, request: web.Request, handler: Any) -> web.StreamResponse:
        # The chat UI is served by the gateway webui (8765) while this API
        # listens on 8766: same host, different port => cross-origin but
        # same-site, so the SameSite=Lax session cookie is still sent when
        # the frontend uses credentials:"include".  Reflect the Origin so
        # credentialed CORS works; Bearer auth needs no cookie at all.
        if request.method == "OPTIONS":
            return web.Response(status=204, headers=self._cors_headers(request))
        response = await handler(request)
        if not response.prepared:
            for key, value in self._cors_headers(request).items():
                response.headers.setdefault(key, value)
        return response

    @staticmethod
    def _cors_headers(request: web.Request) -> dict[str, str]:
        origin = request.headers.get("Origin")
        return {
            "Access-Control-Allow-Origin": origin or "*",
            "Access-Control-Allow-Credentials": "true",
            "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
            "Access-Control-Allow-Headers": "Content-Type, Authorization",
            "Access-Control-Max-Age": "86400",
            "Vary": "Origin",
        }

    @web.middleware
    async def _error_middleware(self, request: web.Request, handler: Any) -> web.StreamResponse:
        try:
            return await handler(request)
        except StoreError as exc:
            return self._json(request, {"error": exc.message}, status=exc.status)
        except web.HTTPException as exc:
            if exc.status == 413:
                return self._json(request, {"error": "文件太大了"}, status=413)
            return self._json(
                request, {"error": exc.reason or "error"}, status=exc.status
            )
        except (ConnectionResetError, asyncio.CancelledError):
            raise
        except Exception:
            self.logger.exception("groupchat API error on {}", request.path)
            return self._json(request, {"error": "服务出了点问题，请稍后再试"}, status=500)

    def _json(
        self, request: web.Request, obj: Any, *, status: int = 200
    ) -> web.Response:
        return web.json_response(
            obj, status=status, headers=self._cors_headers(request)
        )

    @staticmethod
    async def _read_json(request: web.Request) -> dict[str, Any]:
        if request.content_length and request.content_length > 1024 * 1024:
            raise StoreError(413, "内容太大了")
        try:
            data = await request.json()
        except Exception:
            if not request.content_length:
                return {}
            raise StoreError(400, "请求格式不对") from None
        return cast(dict[str, Any], data) if isinstance(data, dict) else {}

    def _request_token(self, request: web.Request) -> str | None:
        auth = request.headers.get("Authorization", "")
        if auth.lower().startswith("bearer "):
            return auth[7:].strip() or None
        token = request.cookies.get(_COOKIE_NAME)
        if token:
            return token
        # EventSource / <img> cannot set headers; allow ?token= on GETs as a
        # fallback for Bearer-based frontends (cookie auth doesn't need it).
        if request.method == "GET":
            return request.query.get("token") or None
        return None

    def _current_user(self, request: web.Request) -> dict[str, Any] | None:
        return self.store.user_by_token(self._request_token(request))

    def _require_user(self, request: web.Request) -> dict[str, Any]:
        user = self._current_user(request)
        if user is None:
            raise StoreError(401, "登录已过期，请重新登录")
        return user

    def _session_response(
        self, request: web.Request, result: dict[str, Any], *, status: int
    ) -> web.Response:
        response = self._json(
            request,
            {"user": result["user"], "token": result["token"]},
            status=status,
        )
        response.set_cookie(
            _COOKIE_NAME, result["token"], path="/", httponly=True,
            samesite="Lax", max_age=SESSION_TTL_SECONDS,
        )
        return response

    # auth handlers
    async def _health(self, request: web.Request) -> web.Response:
        return self._json(request, {"ok": True})

    async def _register(self, request: web.Request) -> web.Response:
        data = await self._read_json(request)
        result = await asyncio.to_thread(
            self.store.register,
            str(data.get("username", "")),
            str(data.get("password", "")),
            str(data.get("display_name", "")),
            allow_register=self.config.allow_register,
        )
        return self._session_response(request, result, status=201)

    async def _login(self, request: web.Request) -> web.Response:
        data = await self._read_json(request)
        result = await asyncio.to_thread(
            self.store.login,
            str(data.get("username", "")),
            str(data.get("password", "")),
        )
        return self._session_response(request, result, status=200)

    async def _logout(self, request: web.Request) -> web.Response:
        await asyncio.to_thread(self.store.logout, self._request_token(request))
        response = self._json(request, {"ok": True})
        response.del_cookie(_COOKIE_NAME, path="/")
        return response

    async def _me(self, request: web.Request) -> web.Response:
        user = await asyncio.to_thread(self._current_user, request)
        return self._json(request, {"user": user})

    async def _update_profile(self, request: web.Request) -> web.Response:
        user = self._require_user(request)
        data = await self._read_json(request)
        updated = await asyncio.to_thread(
            self.store.update_profile, user["id"], str(data.get("display_name", ""))
        )
        return self._json(request, {"user": updated})

    async def _upload_avatar(self, request: web.Request) -> web.Response:
        user = self._require_user(request)
        if request.content_length and request.content_length > 3 * 1024 * 1024:
            raise StoreError(413, "头像图片太大了（上限 2MB）")
        blob = await request.read()
        mime = request.headers.get("Content-Type", "").split(";")[0].strip()
        updated = await asyncio.to_thread(self.store.set_avatar, user["id"], blob, mime)
        return self._json(request, {"user": updated})

    async def _get_avatar(self, request: web.Request) -> web.Response:
        self._require_user(request)
        result = await asyncio.to_thread(
            self.store.get_avatar, int(request.match_info["user_id"])
        )
        if result is None:
            raise StoreError(404, "还没有头像")
        blob, mime = result
        return web.Response(
            body=blob, content_type=mime,
            headers={**self._cors_headers(request), "Cache-Control": "private, max-age=300",
                     "X-Content-Type-Options": "nosniff"},
        )

    # -- tools / skills configuration (real harness config) -------------
    def _config_file(self) -> Path:
        try:
            from daisy.config.loader import get_config_path
            return get_config_path()
        except Exception:
            return Path("~/.daisy/config.json").expanduser()

    def _read_config(self) -> dict[str, Any]:
        try:
            parsed: Any = json.loads(self._config_file().read_text(encoding="utf-8"))
        except Exception:
            return {}
        return cast(dict[str, Any], parsed) if isinstance(parsed, dict) else {}

    def _capabilities_payload(self) -> dict[str, Any]:
        cfg = self._read_config()

        def section_of(parent: dict[str, Any], key: str) -> dict[str, Any]:
            value = parent.get(key)
            return cast(dict[str, Any], value) if isinstance(value, dict) else {}

        tools_cfg = section_of(cfg, "tools")

        def tool(key: str, name: str, desc: str, field: str = "enable") -> dict[str, Any]:
            section = section_of(tools_cfg, key)
            return {"id": key, "name": name, "description": desc,
                    "enabled": bool(section.get(field, True))}
        tools = [
            tool("web", "联网搜索与抓取", "web_search / web_fetch 查最新信息"),
            tool("exec", "执行命令", "在沙箱里运行代码和命令"),
            tool("file", "文件读写", "在工作区创建和修改文件"),
            tool("cliApps", "CLI 应用", "调用已安装的命令行应用"),
            tool("imageGeneration", "生成图片", "需要配置图片模型密钥", field="enabled"),
        ]
        defaults = section_of(section_of(cfg, "agents"), "defaults")
        disabled_raw = defaults.get("disabledSkills")
        disabled: set[str] = (
            {str(item) for item in cast(list[Any], disabled_raw)}
            if isinstance(disabled_raw, list)
            else set()
        )
        skills: list[dict[str, Any]] = []
        roots = [Path(__file__).resolve().parents[2] / "skills",
                 Path("~/.daisy/workspace/skills").expanduser()]
        seen: set[str] = set()
        for root in roots:
            if not root.is_dir():
                continue
            for skill_md in sorted(root.glob("*/SKILL.md")):
                name = skill_md.parent.name
                if name in seen:
                    continue
                seen.add(name)
                desc = ""
                try:
                    for line in skill_md.read_text(encoding="utf-8", errors="ignore").splitlines()[:12]:
                        if line.startswith("description:"):
                            desc = line.split(":", 1)[1].strip().strip('"')[:120]
                            break
                except OSError:
                    pass
                skills.append({"id": name, "name": name, "description": desc,
                               "enabled": name not in disabled})
        model_raw = defaults.get("model")
        model = model_raw if isinstance(model_raw, str) else ""
        return {"tools": tools, "skills": skills, "model": model,
                "note": "开关写入服务器配置，部分工具需重启 daisy 后生效。"}

    async def _capabilities(self, request: web.Request) -> web.Response:
        self._require_user(request)
        return self._json(request, await asyncio.to_thread(self._capabilities_payload))

    async def _set_capability(self, request: web.Request) -> web.Response:
        self._require_user(request)
        data = await self._read_json(request)
        kind, ident, enabled = str(data.get("kind", "")), str(data.get("id", "")), bool(data.get("enabled"))
        def apply() -> dict[str, Any]:
            path = self._config_file()
            cfg = self._read_config()
            if kind == "tool":
                field = "enabled" if ident == "imageGeneration" else "enable"
                if ident not in {"web", "exec", "file", "cliApps", "imageGeneration"}:
                    raise StoreError(404, "找不到这个工具")
                cfg.setdefault("tools", {}).setdefault(ident, {})[field] = enabled
            elif kind == "skill":
                defaults = cfg.setdefault("agents", {}).setdefault("defaults", {})
                disabled = list(defaults.get("disabledSkills") or [])
                if enabled and ident in disabled:
                    disabled.remove(ident)
                elif not enabled and ident not in disabled:
                    disabled.append(ident)
                defaults["disabledSkills"] = disabled
            else:
                raise StoreError(400, "类型不对")
            tmp = path.with_suffix(".json.tmp")
            tmp.write_text(json.dumps(cfg, ensure_ascii=False, indent=2), encoding="utf-8")
            tmp.replace(path)
            return self._capabilities_payload()
        return self._json(request, await asyncio.to_thread(apply))

    # room handlers
    async def _list_rooms(self, request: web.Request) -> web.Response:
        user = self._require_user(request)
        rooms = await asyncio.to_thread(
            self.store.list_rooms, user["id"],
            is_online=self._hub.user_online,
            room_online=self._hub.room_online_users,
        )
        return self._json(request, {"rooms": rooms})

    async def _list_users(self, request: web.Request) -> web.Response:
        user = self._require_user(request)
        users = await asyncio.to_thread(self.store.list_users, user["id"])
        return self._json(request, {"users": users})

    async def _create_room(self, request: web.Request) -> web.Response:
        user = self._require_user(request)
        data = await self._read_json(request)
        room_id, welcome = await asyncio.to_thread(
            self.store.create_room, user, str(data.get("title", ""))
        )
        self.room_workspace(room_id)
        self._broadcast_message(welcome, exclude_user_id=AGENT_USER_ID)
        return self._json(request, {"room_id": room_id}, status=201)

    async def _create_invite(self, request: web.Request) -> web.Response:
        user = self._require_user(request)
        room_id = int(request.match_info["room_id"])
        result = await asyncio.to_thread(self.store.create_invite, user, room_id)
        return self._json(request, result, status=201)

    async def _join_room(self, request: web.Request) -> web.Response:
        user = self._require_user(request)
        data = await self._read_json(request)
        result, join_msg = await asyncio.to_thread(
            self.store.join_room, user, str(data.get("code", ""))
        )
        if join_msg is not None:
            self._broadcast_message(join_msg, exclude_user_id=user["id"])
        return self._json(request, result)

    async def _open_dm(self, request: web.Request) -> web.Response:
        user = self._require_user(request)
        data = await self._read_json(request)
        try:
            other_id = int(data.get("user_id") or 0)
        except (TypeError, ValueError):
            raise StoreError(404, "找不到这个用户") from None
        room_id, created = await asyncio.to_thread(
            self.store.open_dm, user, other_id
        )
        if created:
            self.room_workspace(room_id)
            self._notify_members(
                room_id, {"type": "room_update", "room_id": room_id},
                exclude=user["id"],
            )
        return self._json(
            request, {"room_id": room_id}, status=201 if created else 200
        )

    # message / file handlers
    async def _list_messages(self, request: web.Request) -> web.Response:
        user = self._require_user(request)
        room_id = int(request.match_info["room_id"])
        try:
            before = int(request.query.get("before") or 0)
            after = int(request.query.get("after") or 0)
        except ValueError:
            raise StoreError(400, "分页参数不对") from None
        messages = await asyncio.to_thread(
            self.store.list_messages, user, room_id, before=before, after=after
        )
        return self._json(request, {"messages": messages})

    async def _post_message(self, request: web.Request) -> web.Response:
        user = self._require_user(request)
        room_id = int(request.match_info["room_id"])
        data = await self._read_json(request)
        reply_to_id = data.get("reply_to_id") or None
        if reply_to_id is not None:
            try:
                reply_to_id = int(reply_to_id)
            except (TypeError, ValueError):
                raise StoreError(400, "引用的消息不在这个聊天里") from None
        room, message, created = await asyncio.to_thread(
            self.store.post_message,
            user, room_id, str(data.get("content", "")),
            reply_to_id=reply_to_id,
            client_msg_id=str(data.get("client_msg_id") or "") or None,
        )
        if not created:  # idempotent retry: no rebroadcast, no re-trigger
            return self._json(
                request, {"message": message, "agent_triggered": False}
            )
        self._broadcast_message(message, exclude_user_id=user["id"])
        triggered = await self._maybe_trigger_agent(
            room, user, message["content"], message["id"]
        )
        return self._json(
            request, {"message": message, "agent_triggered": triggered}, status=201
        )

    async def _upload_file(self, request: web.Request) -> web.Response:
        user = self._require_user(request)
        room_id = int(request.match_info["room_id"])
        name, mime, blob = await self._read_upload(request)
        if not blob or len(blob) > self.config.max_file_bytes:
            limit_mb = self.config.max_file_bytes // 1024 // 1024
            raise StoreError(413, f"文件大小需在 1B-{limit_mb}MB")
        message = await asyncio.to_thread(
            self.store.upload_file, user, room_id, name, mime, blob
        )
        self._sync_upload_to_workspace(room_id, name, blob, mime)
        self._broadcast_message(message, exclude_user_id=user["id"])
        return self._json(request, {"message": message}, status=201)

    async def _read_upload(
        self, request: web.Request
    ) -> tuple[str, str, bytes]:
        """Accept multipart/form-data (field ``file``) or the demo's raw body."""
        if request.content_type == "multipart/form-data":
            reader = await request.multipart()
            async for part in reader:
                # Nested multipart parts arrive as MultipartReader, not a file.
                if not isinstance(part, BodyPartReader):
                    continue
                filename = part.filename
                if not filename:
                    continue
                chunks: list[bytes] = []
                size = 0
                while True:
                    chunk = await part.read_chunk()
                    if not chunk:
                        break
                    size += len(chunk)
                    if size > self.config.max_file_bytes:
                        raise StoreError(413, "文件太大了")
                    chunks.append(chunk)
                name = (
                    Path(request.query.get("name") or filename).name[:120]
                    or "file"
                )
                mime = (
                    part.headers.get("Content-Type")
                    or "application/octet-stream"
                )
                return name, mime, b"".join(chunks)
            raise StoreError(400, "没有收到文件")
        name = Path(
            request.query.get("name")
            or request.headers.get("X-Filename", "file")
        ).name[:120] or "file"
        mime = request.content_type or "application/octet-stream"
        blob = await request.read()
        return name, mime, blob

    async def _download_file(self, request: web.Request) -> web.Response:
        user = self._require_user(request)
        file_id = int(request.match_info["file_id"])
        result = await asyncio.to_thread(self.store.download_file, user, file_id)
        return web.Response(
            body=result["blob"],
            content_type=result["mime"],
            headers={
                **self._cors_headers(request),
                "Content-Disposition": (
                    "inline; filename*=UTF-8''" + quote(result["name"])
                ),
            },
        )

    async def _preview_file(self, request: web.Request) -> web.Response:
        """Serve a room-workspace file (e.g. agent-built HTML) to members."""
        user = self._require_user(request)
        room_id = int(request.match_info["room_id"])
        await asyncio.to_thread(self.store.require_member, user, room_id)
        workspace = self.room_workspace(room_id).resolve()
        target = (workspace / request.match_info["path"]).resolve()
        if workspace not in target.parents or not target.is_file():
            raise StoreError(404, "找不到这条内容")
        if target.stat().st_size > self.config.max_file_bytes:
            raise StoreError(413, "文件太大了")
        mime = mimetypes.guess_type(target.name)[0] or "application/octet-stream"
        return web.Response(
            body=await asyncio.to_thread(target.read_bytes),
            content_type=mime,
            headers={
                **self._cors_headers(request),
                "Cache-Control": "no-store",
                "X-Content-Type-Options": "nosniff",
                # Agent-built HTML renders in a sandboxed iframe; this
                # header keeps direct navigation equally isolated.
                "Content-Security-Policy": "sandbox allow-scripts",
                "Content-Disposition": (
                    "inline; filename*=UTF-8''" + quote(target.name)
                ),
            },
        )

    # room action handlers
    async def _room_read(self, request: web.Request) -> web.Response:
        user = self._require_user(request)
        room_id = int(request.match_info["room_id"])
        data = await self._read_json(request)
        try:
            message_id = int(data.get("message_id") or 0)
        except (TypeError, ValueError):
            message_id = 0
        last = await asyncio.to_thread(
            self.store.mark_read, user, room_id, message_id
        )
        self._hub.publish_room(room_id, {
            "type": "read", "room_id": room_id,
            "user_id": user["id"], "message_id": last,
        })
        return self._json(request, {"ok": True, "message_id": last})

    async def _room_typing(self, request: web.Request) -> web.Response:
        user = self._require_user(request)
        room_id = int(request.match_info["room_id"])
        # membership check (403 for non-members, same as the demo)
        await asyncio.to_thread(self.store.require_member, user, room_id)
        self._hub.publish_room(room_id, {
            "type": "typing", "room_id": room_id,
            "user_id": user["id"], "sender_name": user["display_name"],
        })
        return self._json(request, {"ok": True})

    async def _room_announcement(self, request: web.Request) -> web.Response:
        user = self._require_user(request)
        room_id = int(request.match_info["room_id"])
        data = await self._read_json(request)
        text = await asyncio.to_thread(
            self.store.set_announcement, user, room_id,
            str(data.get("announcement", "")),
        )
        self._hub.publish_room(room_id, {
            "type": "announcement", "room_id": room_id, "announcement": text,
        })
        self._notify_members(room_id, {"type": "room_update", "room_id": room_id})
        return self._json(request, {"ok": True, "announcement": text})

    async def _room_rename(self, request: web.Request) -> web.Response:
        user = self._require_user(request)
        room_id = int(request.match_info["room_id"])
        data = await self._read_json(request)
        title = await asyncio.to_thread(
            self.store.rename_room, user, room_id, str(data.get("title", ""))
        )
        self._hub.publish_room(room_id, {
            "type": "room_update", "room_id": room_id, "title": title,
        })
        self._notify_members(room_id, {"type": "room_update", "room_id": room_id})
        return self._json(request, {"ok": True, "title": title})

    async def _room_kick(self, request: web.Request) -> web.Response:
        user = self._require_user(request)
        room_id = int(request.match_info["room_id"])
        data = await self._read_json(request)
        target = _int_or_zero(data.get("user_id"))
        await asyncio.to_thread(self.store.kick_member, user, room_id, target)
        self._hub.publish_room(room_id, {
            "type": "member_left", "room_id": room_id, "user_id": target,
        })
        self._hub.publish_user(target, {"type": "room_update", "room_id": room_id})
        self._notify_members(room_id, {"type": "room_update", "room_id": room_id})
        return self._json(request, {"ok": True})

    async def _room_transfer(self, request: web.Request) -> web.Response:
        user = self._require_user(request)
        room_id = int(request.match_info["room_id"])
        data = await self._read_json(request)
        target = _int_or_zero(data.get("user_id"))
        await asyncio.to_thread(self.store.transfer_owner, user, room_id, target)
        self._notify_members(room_id, {"type": "room_update", "room_id": room_id})
        return self._json(request, {"ok": True})

    async def _room_leave(self, request: web.Request) -> web.Response:
        user = self._require_user(request)
        room_id = int(request.match_info["room_id"])
        await asyncio.to_thread(self.store.leave_room, user, room_id)
        self._hub.publish_room(room_id, {
            "type": "member_left", "room_id": room_id, "user_id": user["id"],
        })
        self._hub.publish_user(
            user["id"], {"type": "room_update", "room_id": room_id}
        )
        self._notify_members(room_id, {"type": "room_update", "room_id": room_id})
        return self._json(request, {"ok": True})

    async def _message_recall(self, request: web.Request) -> web.Response:
        user = self._require_user(request)
        message_id = int(request.match_info["message_id"])
        room_id, message = await asyncio.to_thread(
            self.store.recall_message, user, message_id
        )
        self._hub.publish_room(room_id, {
            "type": "recall", "room_id": room_id, "message": message,
        })
        self._notify_members(room_id, {"type": "room_update", "room_id": room_id})
        return self._json(request, {"ok": True, "message": message})

    async def _message_reactions(self, request: web.Request) -> web.Response:
        user = self._require_user(request)
        message_id = int(request.match_info["message_id"])
        data = await self._read_json(request)
        room_id, message = await asyncio.to_thread(
            self.store.toggle_reaction, user, message_id, str(data.get("emoji", ""))
        )
        self._hub.publish_room(room_id, {
            "type": "reaction", "room_id": room_id, "message": message,
        })
        return self._json(request, {"ok": True, "message": message})

    async def _search_messages(self, request: web.Request) -> web.Response:
        user = self._require_user(request)
        room_id = int(request.match_info["room_id"])
        messages = await asyncio.to_thread(
            self.store.search_messages, user, room_id, request.query.get("q", "")
        )
        return self._json(request, {"messages": messages})

    # SSE handlers
    async def _sse_response(
        self, request: web.Request, queue: asyncio.Queue[dict[str, Any] | None]
    ) -> web.StreamResponse:
        response = web.StreamResponse(headers={
            **self._cors_headers(request),
            "Content-Type": "text/event-stream; charset=utf-8",
            "Cache-Control": "no-cache",
            "X-Accel-Buffering": "no",
        })
        await response.prepare(request)
        try:
            await response.write(b"retry: 3000\n\n")
            while True:
                try:
                    event = await asyncio.wait_for(queue.get(), timeout=25)
                except TimeoutError:
                    await response.write(b": ping\n\n")
                    continue
                if event is None:  # channel stopping
                    break
                payload = json.dumps(event, ensure_ascii=False)
                await response.write(f"data: {payload}\n\n".encode())
        except (ConnectionResetError, asyncio.CancelledError):
            pass
        return response

    async def _room_events(self, request: web.Request) -> web.StreamResponse:
        user = self._require_user(request)
        room_id = int(request.match_info["room_id"])
        # membership check before subscribing (403 for non-members)
        await asyncio.to_thread(self.store.require_member, user, room_id)
        queue = self._hub.subscribe_room(room_id, user["id"])
        try:
            return await self._sse_response(request, queue)
        finally:
            self._hub.unsubscribe_room(room_id, queue, user["id"])

    async def _user_events(self, request: web.Request) -> web.StreamResponse:
        user = self._require_user(request)
        queue = self._hub.subscribe_user(user["id"])
        try:
            return await self._sse_response(request, queue)
        finally:
            self._hub.unsubscribe_user(user["id"], queue)


__all__ = ["GroupChatChannel", "GroupChatConfig"]
