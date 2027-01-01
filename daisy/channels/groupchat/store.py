"""Synchronous SQLite storage for the groupchat channel.

Ported from the standalone ``groupchat/app.py`` demo service: same schema,
same migrations, same public dict shapes, so an existing demo database file
can be reused as-is (point ``channels.groupchat.dbPath`` at it).  All access
is serialised with a re-entrant lock; connections are short-lived per call
and the database runs in WAL mode, which is plenty for a handful of users.
"""

from __future__ import annotations

import base64
import hashlib
import hmac
import json
import re
import secrets
import sqlite3
import threading
import time
from collections.abc import Callable, Generator
from contextlib import contextmanager
from pathlib import Path
from typing import Any

AGENT_NAME = "daisy"
AGENT_USER_ID = 0  # virtual sender id for agent messages
SESSION_TTL_SECONDS = 30 * 86400
INVITE_TTL_SECONDS = 7 * 86400
RECALL_WINDOW_SECONDS = 120

SCHEMA = """
CREATE TABLE IF NOT EXISTS users(
  id INTEGER PRIMARY KEY, username TEXT UNIQUE NOT NULL, display_name TEXT NOT NULL,
  password_hash TEXT NOT NULL, color TEXT NOT NULL, created_at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS sessions(
  token TEXT PRIMARY KEY, user_id INTEGER NOT NULL, expires_at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS rooms(
  id INTEGER PRIMARY KEY, kind TEXT NOT NULL CHECK(kind IN ('group','private_dm','private_agent')),
  title TEXT NOT NULL, created_by INTEGER, created_at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS members(
  room_id INTEGER NOT NULL, user_id INTEGER NOT NULL, role TEXT NOT NULL DEFAULT 'member',
  joined_at INTEGER NOT NULL, PRIMARY KEY(room_id,user_id));
CREATE TABLE IF NOT EXISTS messages(
  id INTEGER PRIMARY KEY, room_id INTEGER NOT NULL, sender_id INTEGER NOT NULL,
  sender_name TEXT NOT NULL, kind TEXT NOT NULL DEFAULT 'text', content TEXT NOT NULL DEFAULT '',
  file_id INTEGER, created_at INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS idx_messages_room ON messages(room_id,id);
CREATE TABLE IF NOT EXISTS files(
  id INTEGER PRIMARY KEY, room_id INTEGER NOT NULL, message_id INTEGER,
  uploader_id INTEGER NOT NULL, name TEXT NOT NULL, mime TEXT NOT NULL,
  size INTEGER NOT NULL, blob BLOB NOT NULL, created_at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS reactions(
  message_id INTEGER NOT NULL, user_id INTEGER NOT NULL, emoji TEXT NOT NULL,
  created_at INTEGER NOT NULL, PRIMARY KEY(message_id,user_id,emoji));
CREATE TABLE IF NOT EXISTS invite_codes(
  code TEXT PRIMARY KEY, room_id INTEGER NOT NULL, created_by INTEGER NOT NULL,
  expires_at INTEGER NOT NULL, max_uses INTEGER NOT NULL DEFAULT 10, uses INTEGER NOT NULL DEFAULT 0);
"""

MIGRATIONS = [
    ("members", "last_read_message_id", "INTEGER NOT NULL DEFAULT 0"),
    ("members", "mentioned", "INTEGER NOT NULL DEFAULT 0"),
    ("rooms", "announcement", "TEXT NOT NULL DEFAULT ''"),
    ("messages", "reply_to_id", "INTEGER"),
    ("messages", "recalled", "INTEGER NOT NULL DEFAULT 0"),
    ("messages", "mentions", "TEXT NOT NULL DEFAULT '[]'"),
    ("messages", "client_msg_id", "TEXT"),
    ("users", "avatar_blob", "BLOB"),
    ("users", "avatar_mime", "TEXT NOT NULL DEFAULT ''"),
    ("users", "avatar_updated_at", "INTEGER NOT NULL DEFAULT 0"),
]

COLORS = ["#e0654f", "#4f7de0", "#3aa655", "#9b59c9", "#e0a44f", "#4fb8c9", "#c94f7d", "#7d8c3a"]


def _now() -> int:
    return int(time.time())


def _lastrowid(cur: sqlite3.Cursor) -> int:
    if cur.lastrowid is None:
        raise RuntimeError("insert did not produce a row id")
    return cur.lastrowid


class StoreError(Exception):
    """Domain error carrying the HTTP status the API layer should return."""

    def __init__(self, status: int, message: str):
        super().__init__(message)
        self.status = status
        self.message = message


def hash_password(password: str, salt: bytes | None = None) -> str:
    salt = salt or secrets.token_bytes(16)
    digest = hashlib.pbkdf2_hmac("sha256", password.encode(), salt, 200_000)
    return (
        f"pbkdf2$200000${base64.b64encode(salt).decode()}"
        f"${base64.b64encode(digest).decode()}"
    )


def check_password(password: str, stored: str) -> bool:
    try:
        _, rounds, salt_b64, digest_b64 = stored.split("$")
        digest = hashlib.pbkdf2_hmac(
            "sha256", password.encode(), base64.b64decode(salt_b64), int(rounds)
        )
        return hmac.compare_digest(base64.b64encode(digest).decode(), digest_b64)
    except Exception:
        return False


def user_public(row: sqlite3.Row) -> dict[str, Any]:
    keys = row.keys()
    return {
        "id": row["id"],
        "username": row["username"],
        "display_name": row["display_name"],
        "color": row["color"],
        "has_avatar": bool(row["avatar_blob"]) if "avatar_blob" in keys else False,
        "avatar_updated_at": row["avatar_updated_at"] if "avatar_updated_at" in keys else 0,
    }


class GroupChatStore:
    """All groupchat persistence. Thread-safe; every method is synchronous."""

    def __init__(self, db_path: str | Path):
        self.db_path = Path(db_path).expanduser()
        self._lock = threading.RLock()
        self.init_db()

    # -- plumbing ------------------------------------------------------
    @contextmanager
    def _conn(self) -> Generator[sqlite3.Connection]:
        with self._lock:
            self.db_path.parent.mkdir(parents=True, exist_ok=True)
            conn = sqlite3.connect(self.db_path, timeout=30)
            conn.row_factory = sqlite3.Row
            try:
                conn.execute("PRAGMA journal_mode=WAL")
                conn.execute("PRAGMA foreign_keys=ON")
                with conn:  # commit on success, rollback on error
                    yield conn
            finally:
                conn.close()

    def init_db(self) -> None:
        with self._conn() as conn:
            conn.executescript(SCHEMA)
            for table, column, decl in MIGRATIONS:  # compat with old DBs
                cols = [r[1] for r in conn.execute(f"PRAGMA table_info({table})")]
                if column not in cols:
                    conn.execute(f"ALTER TABLE {table} ADD COLUMN {column} {decl}")
            conn.execute(
                "CREATE UNIQUE INDEX IF NOT EXISTS idx_messages_client"
                " ON messages(room_id,sender_id,client_msg_id)"
                " WHERE client_msg_id IS NOT NULL"
            )

    # -- auth ----------------------------------------------------------
    def _start_session(self, conn: sqlite3.Connection, user_id: int) -> str:
        token = secrets.token_urlsafe(32)
        conn.execute(
            "INSERT INTO sessions VALUES(?,?,?)",
            (token, user_id, _now() + SESSION_TTL_SECONDS),
        )
        return token

    def register(
        self, username: str, password: str, display_name: str = "",
        *, allow_register: bool = True,
    ) -> dict[str, Any]:
        """Create a user (+ private_agent room) and a session.

        Returns ``{"user": ..., "token": ...}``.
        """
        if not allow_register:
            raise StoreError(403, "暂时不开放注册")
        username = str(username or "").strip().lower()
        display = str(display_name or "").strip() or username
        if not re.fullmatch(r"[a-z0-9_.-]{2,32}", username):
            raise StoreError(400, "用户名需 2-32 位字母/数字/._-")
        if len(password or "") < 6:
            raise StoreError(400, "密码至少 6 位")
        with self._conn() as conn:
            if conn.execute(
                "SELECT 1 FROM users WHERE username=?", (username,)
            ).fetchone():
                raise StoreError(409, "用户名已被注册")
            color = COLORS[secrets.randbelow(len(COLORS))]
            cur = conn.execute(
                "INSERT INTO users(username,display_name,password_hash,color,created_at)"
                " VALUES(?,?,?,?,?)",
                (username, display, hash_password(password), color, _now()),
            )
            user_id = _lastrowid(cur)
            # private agent room （悄悄话）
            cur = conn.execute(
                "INSERT INTO rooms(kind,title,created_by,created_at)"
                " VALUES('private_agent',?,?,?)",
                (f"和 {AGENT_NAME} 悄悄话", user_id, _now()),
            )
            private_room_id = _lastrowid(cur)
            conn.execute(
                "INSERT INTO members(room_id,user_id,role,joined_at) VALUES(?,?,'owner',?)",
                (private_room_id, user_id, _now()),
            )
            self._insert_message(
                conn, private_room_id, AGENT_USER_ID, AGENT_NAME,
                f"你好 {display}，我是 daisy 🐈。这里是只有你能看到的悄悄话，"
                "直接发消息我就会回。查资料、写东西、做网页、处理文件、定提醒都可以找我；"
                "想和朋友一起用，点左上角「建群」，再把邀请码发给他们，群里 @daisy 我才会干活。",
            )
            token = self._start_session(conn, user_id)
            user = conn.execute("SELECT * FROM users WHERE id=?", (user_id,)).fetchone()
        return {"user": user_public(user), "token": token}

    def login(self, username: str, password: str) -> dict[str, Any]:
        username = str(username or "").strip().lower()
        with self._conn() as conn:
            user = conn.execute(
                "SELECT * FROM users WHERE username=?", (username,)
            ).fetchone()
            if not user or not check_password(str(password or ""), user["password_hash"]):
                raise StoreError(401, "用户名或密码不对")
            token = self._start_session(conn, user["id"])
        return {"user": user_public(user), "token": token}

    def logout(self, token: str | None) -> None:
        if token:
            with self._conn() as conn:
                conn.execute("DELETE FROM sessions WHERE token=?", (token,))

    def user_by_token(self, token: str | None) -> dict[str, Any] | None:
        if not token:
            return None
        with self._conn() as conn:
            row = conn.execute(
                "SELECT u.* FROM sessions s JOIN users u ON u.id=s.user_id"
                " WHERE s.token=? AND s.expires_at>?",
                (token, _now()),
            ).fetchone()
        return user_public(row) if row else None

    # -- rooms ---------------------------------------------------------
    def _room_row(self, conn: sqlite3.Connection, room_id: int) -> sqlite3.Row:
        room = conn.execute("SELECT * FROM rooms WHERE id=?", (room_id,)).fetchone()
        if not room:
            raise StoreError(404, "这个聊天不存在或已被删除")
        return room

    def _require_member(
        self, conn: sqlite3.Connection, room_id: int, user_id: int
    ) -> sqlite3.Row:
        room = self._room_row(conn, room_id)
        member = conn.execute(
            "SELECT 1 FROM members WHERE room_id=? AND user_id=?", (room_id, user_id)
        ).fetchone()
        if not member:
            raise StoreError(403, "你不在这个聊天里")
        return room

    def require_member(self, user: dict[str, Any], room_id: int) -> dict[str, Any]:
        """Return the room dict, raising 404/403 like the demo service."""
        with self._conn() as conn:
            return dict(self._require_member(conn, room_id, user["id"]))

    def get_room(self, room_id: int) -> dict[str, Any] | None:
        with self._conn() as conn:
            row = conn.execute("SELECT * FROM rooms WHERE id=?", (room_id,)).fetchone()
        return dict(row) if row else None

    def member_ids(self, room_id: int) -> list[int]:
        with self._conn() as conn:
            return [
                r[0]
                for r in conn.execute(
                    "SELECT user_id FROM members WHERE room_id=?", (room_id,)
                )
            ]

    def list_rooms(
        self,
        user_id: int,
        *,
        is_online: Callable[[int], bool] | None = None,
        room_online: Callable[[int], set[int]] | None = None,
    ) -> list[dict[str, Any]]:
        with self._conn() as conn:
            rows = conn.execute(
                "SELECT r.*, mb.role AS my_role, mb.mentioned AS mentioned,"
                " (SELECT content FROM messages m WHERE m.room_id=r.id"
                "  ORDER BY m.id DESC LIMIT 1) AS last_msg,"
                " (SELECT sender_name FROM messages m WHERE m.room_id=r.id"
                "  ORDER BY m.id DESC LIMIT 1) AS last_sender,"
                " (SELECT created_at FROM messages m WHERE m.room_id=r.id"
                "  ORDER BY m.id DESC LIMIT 1) AS last_at,"
                " (SELECT MAX(id) FROM messages m WHERE m.room_id=r.id) AS last_id,"
                " (SELECT COUNT(*) FROM messages m WHERE m.room_id=r.id"
                "  AND m.id>mb.last_read_message_id AND m.sender_id!=?) AS unread"
                " FROM rooms r JOIN members mb ON mb.room_id=r.id AND mb.user_id=?"
                " ORDER BY COALESCE(last_id,0) DESC, r.id",
                (user_id, user_id),
            ).fetchall()
            rooms: list[dict[str, Any]] = []
            for r in rows:
                members = conn.execute(
                    "SELECT u.id,u.username,u.display_name,u.color,(u.avatar_blob IS NOT NULL) AS has_avatar,u.avatar_updated_at,mb.role,"
                    " mb.last_read_message_id FROM members mb"
                    " JOIN users u ON u.id=mb.user_id WHERE mb.room_id=?",
                    (r["id"],),
                ).fetchall()
                online_here: set[int] = room_online(r["id"]) if room_online else set()
                rooms.append({
                    "id": r["id"], "kind": r["kind"], "title": r["title"],
                    "announcement": r["announcement"] or "",
                    "my_role": r["my_role"], "unread": r["unread"],
                    "mentioned": bool(r["mentioned"]),
                    "last_msg": r["last_msg"] or "",
                    "last_sender": r["last_sender"] or "",
                    "last_at": r["last_at"], "last_id": r["last_id"] or 0,
                    "members": [
                        dict(
                            m,
                            has_avatar=bool(m["has_avatar"]),
                            online=bool(
                                (is_online(m["id"]) if is_online else False)
                                or m["id"] in online_here
                            ),
                        )
                        for m in members
                    ],
                })
        return rooms

    def update_profile(self, user_id: int, display_name: str) -> dict[str, Any]:
        name = str(display_name or "").strip()[:40]
        if not name:
            raise StoreError(400, "姓名不能为空")
        with self._conn() as conn:
            conn.execute("UPDATE users SET display_name=? WHERE id=?", (name, user_id))
            row = conn.execute("SELECT * FROM users WHERE id=?", (user_id,)).fetchone()
        return user_public(row)

    def set_avatar(self, user_id: int, blob: bytes, mime: str) -> dict[str, Any]:
        if not mime.startswith("image/"):
            raise StoreError(400, "头像必须是图片")
        if len(blob) > 2 * 1024 * 1024:
            raise StoreError(413, "头像图片太大了（上限 2MB）")
        with self._conn() as conn:
            conn.execute(
                "UPDATE users SET avatar_blob=?,avatar_mime=?,avatar_updated_at=? WHERE id=?",
                (blob, mime, _now(), user_id),
            )
            row = conn.execute("SELECT * FROM users WHERE id=?", (user_id,)).fetchone()
        return user_public(row)

    def get_avatar(self, user_id: int) -> tuple[bytes, str] | None:
        with self._conn() as conn:
            row = conn.execute(
                "SELECT avatar_blob,avatar_mime FROM users WHERE id=?", (user_id,)
            ).fetchone()
        if not row or not row["avatar_blob"]:
            return None
        return bytes(row["avatar_blob"]), row["avatar_mime"] or "image/png"

    def list_users(self, user_id: int) -> list[dict[str, Any]]:
        """Users the caller may DM: themself plus members of shared groups.

        Strangers who merely registered on the same instance are not
        listed; you meet people through a group (invite code) first.
        """
        with self._conn() as conn:
            rows = conn.execute(
                "SELECT * FROM users WHERE id=? OR id IN ("
                " SELECT mb.user_id FROM members mb"
                " JOIN rooms r ON r.id=mb.room_id AND r.kind='group'"
                " WHERE mb.room_id IN ("
                "  SELECT room_id FROM members WHERE user_id=?))"
                " ORDER BY display_name",
                (user_id, user_id),
            ).fetchall()
        return [user_public(r) for r in rows]

    def create_room(self, user: dict[str, Any], title: str) -> tuple[int, dict[str, Any]]:
        """Returns (room_id, welcome_message)."""
        title = str(title or "").strip()[:60] or "我们的群"
        with self._conn() as conn:
            cur = conn.execute(
                "INSERT INTO rooms(kind,title,created_by,created_at) VALUES('group',?,?,?)",
                (title, user["id"], _now()),
            )
            room_id = _lastrowid(cur)
            conn.execute(
                "INSERT INTO members(room_id,user_id,role,joined_at) VALUES(?,?,'owner',?)",
                (room_id, user["id"], _now()),
            )
            welcome = self._insert_message(
                conn, room_id, AGENT_USER_ID, AGENT_NAME,
                f"群「{title}」建好了。在群里 @daisy 我才会干活；"
                "点右上角「…」里的邀请，把邀请码发给朋友就能拉人进来。",
            )
        return room_id, welcome

    def create_invite(self, user: dict[str, Any], room_id: int) -> dict[str, Any]:
        with self._conn() as conn:
            room = self._require_member(conn, room_id, user["id"])
            if room["kind"] != "group":
                raise StoreError(400, "只有群聊可以邀请")
            code = secrets.token_urlsafe(9)
            conn.execute(
                "INSERT INTO invite_codes VALUES(?,?,?,?,10,0)",
                (code, room_id, user["id"], _now() + INVITE_TTL_SECONDS),
            )
        return {"code": code, "expires_in_days": 7}

    def join_room(
        self, user: dict[str, Any], code: str
    ) -> tuple[dict[str, Any], dict[str, Any] | None]:
        """Returns ({"room_id", "title"}, join_message_or_None)."""
        code = str(code or "").strip()
        with self._conn() as conn:
            invite = conn.execute(
                "SELECT * FROM invite_codes WHERE code=?", (code,)
            ).fetchone()
            if (
                not invite
                or invite["expires_at"] < _now()
                or invite["uses"] >= invite["max_uses"]
            ):
                raise StoreError(400, "邀请码无效或已过期")
            room_id = invite["room_id"]
            already = conn.execute(
                "SELECT 1 FROM members WHERE room_id=? AND user_id=?",
                (room_id, user["id"]),
            ).fetchone()
            join_msg = None
            if not already:
                conn.execute(
                    "INSERT INTO members(room_id,user_id,role,joined_at)"
                    " VALUES(?,?,'member',?)",
                    (room_id, user["id"], _now()),
                )
                conn.execute(
                    "UPDATE invite_codes SET uses=uses+1 WHERE code=?", (code,)
                )
                join_msg = self._insert_message(
                    conn, room_id, AGENT_USER_ID, AGENT_NAME,
                    f"{user['display_name']} 加入了群聊 👋",
                )
            room = conn.execute(
                "SELECT title FROM rooms WHERE id=?", (room_id,)
            ).fetchone()
        return {"room_id": room_id, "title": room["title"]}, join_msg

    def open_dm(self, user: dict[str, Any], other_id: int) -> tuple[int, bool]:
        """Returns (room_id, created)."""
        with self._conn() as conn:
            other = conn.execute(
                "SELECT * FROM users WHERE id=?", (other_id,)
            ).fetchone()
            if not other or other_id == user["id"]:
                raise StoreError(404, "找不到这个用户")
            row = conn.execute(
                "SELECT r.id FROM rooms r WHERE r.kind='private_dm'"
                " AND EXISTS(SELECT 1 FROM members WHERE room_id=r.id AND user_id=?)"
                " AND EXISTS(SELECT 1 FROM members WHERE room_id=r.id AND user_id=?)",
                (user["id"], other_id),
            ).fetchone()
            if row:
                return int(row["id"]), False
            # New DMs only between people who share a group; an existing
            # DM (above) keeps working even after leaving the group.
            shared = conn.execute(
                "SELECT 1 FROM members a JOIN members b ON b.room_id=a.room_id"
                " JOIN rooms r ON r.id=a.room_id AND r.kind='group'"
                " WHERE a.user_id=? AND b.user_id=? LIMIT 1",
                (user["id"], other_id),
            ).fetchone()
            if not shared:
                raise StoreError(403, "你们还没有共同的群聊，先在群里认识一下吧")
            title = f"{user['display_name']} & {other['display_name']}"
            cur = conn.execute(
                "INSERT INTO rooms(kind,title,created_by,created_at)"
                " VALUES('private_dm',?,?,?)",
                (title, user["id"], _now()),
            )
            room_id = _lastrowid(cur)
            for uid in (user["id"], other_id):
                conn.execute(
                    "INSERT INTO members(room_id,user_id,role,joined_at)"
                    " VALUES(?,?,'member',?)",
                    (room_id, uid, _now()),
                )
        return room_id, True

    # -- messages ------------------------------------------------------
    def _message_public(
        self, conn: sqlite3.Connection, row: sqlite3.Row
    ) -> dict[str, Any]:
        keys = row.keys()
        recalled = bool(row["recalled"]) if "recalled" in keys else False
        msg: dict[str, Any] = {
            "id": row["id"], "room_id": row["room_id"],
            "sender_id": row["sender_id"], "sender_name": row["sender_name"],
            "kind": row["kind"],
            "content": "撤回了一条消息" if recalled else row["content"],
            "created_at": row["created_at"], "file": None, "recalled": recalled,
            "reply_to": None, "reactions": [],
            "mentions": (
                json.loads(row["mentions"] or "[]") if "mentions" in keys else []
            ),
            "client_msg_id": row["client_msg_id"] if "client_msg_id" in keys else None,
        }
        if row["file_id"] and not recalled:
            f = conn.execute(
                "SELECT id,name,mime,size FROM files WHERE id=?", (row["file_id"],)
            ).fetchone()
            if f:
                msg["file"] = dict(f)
        reply_to_id = row["reply_to_id"] if "reply_to_id" in keys else None
        if reply_to_id:
            r = conn.execute(
                "SELECT id,sender_name,content,recalled FROM messages WHERE id=?",
                (reply_to_id,),
            ).fetchone()
            if r:
                msg["reply_to"] = {
                    "id": r["id"], "sender_name": r["sender_name"],
                    "content": "撤回了一条消息" if r["recalled"] else r["content"][:120],
                }
        for r in conn.execute(
            "SELECT emoji, COUNT(*) AS n, GROUP_CONCAT(user_id) AS users"
            " FROM reactions WHERE message_id=? GROUP BY emoji",
            (row["id"],),
        ):
            msg["reactions"].append({
                "emoji": r["emoji"], "count": r["n"],
                "users": [int(u) for u in r["users"].split(",")],
            })
        read_by = [
            r[0]
            for r in conn.execute(
                "SELECT user_id FROM members WHERE room_id=?"
                " AND last_read_message_id>=? AND user_id!=?",
                (row["room_id"], row["id"], row["sender_id"]),
            )
        ]
        msg["read_by"] = read_by
        msg["read_count"] = len(read_by)
        return msg

    def _insert_message(
        self,
        conn: sqlite3.Connection,
        room_id: int,
        sender_id: int,
        sender_name: str,
        content: str,
        *,
        kind: str = "text",
        file_id: int | None = None,
        reply_to_id: int | None = None,
        client_msg_id: str | None = None,
    ) -> dict[str, Any]:
        members = conn.execute(
            "SELECT mb.user_id, u.username FROM members mb"
            " JOIN users u ON u.id=mb.user_id WHERE mb.room_id=?",
            (room_id,),
        ).fetchall()
        mentioned = [
            m["username"]
            for m in members
            if m["user_id"] != sender_id
            and re.search(r"@" + re.escape(m["username"]) + r"\b", content)
        ]
        cur = conn.execute(
            "INSERT INTO messages(room_id,sender_id,sender_name,kind,content,file_id,"
            "created_at,reply_to_id,mentions,client_msg_id) VALUES(?,?,?,?,?,?,?,?,?,?)",
            (
                room_id, sender_id, sender_name, kind, content, file_id, _now(),
                reply_to_id, json.dumps(mentioned), client_msg_id,
            ),
        )
        msg_id = _lastrowid(cur)
        if sender_id != AGENT_USER_ID:  # sender has read up to own message
            conn.execute(
                "UPDATE members SET last_read_message_id=MAX(last_read_message_id,?),"
                " mentioned=0 WHERE room_id=? AND user_id=?",
                (msg_id, room_id, sender_id),
            )
        for m in members:
            if m["username"] in mentioned:
                conn.execute(
                    "UPDATE members SET mentioned=1 WHERE room_id=? AND user_id=?",
                    (room_id, m["user_id"]),
                )
        row = conn.execute("SELECT * FROM messages WHERE id=?", (msg_id,)).fetchone()
        return self._message_public(conn, row)

    def store_agent_message(
        self, room_id: int, content: str, *, kind: str = "text"
    ) -> dict[str, Any]:
        with self._conn() as conn:
            self._room_row(conn, room_id)
            return self._insert_message(
                conn, room_id, AGENT_USER_ID, AGENT_NAME, content, kind=kind
            )

    def list_messages(
        self, user: dict[str, Any], room_id: int, *, before: int = 0, after: int = 0
    ) -> list[dict[str, Any]]:
        with self._conn() as conn:
            self._require_member(conn, room_id, user["id"])
            if after:  # reconnect catch-up
                rows = conn.execute(
                    "SELECT * FROM messages WHERE room_id=? AND id>?"
                    " ORDER BY id LIMIT 500",
                    (room_id, after),
                ).fetchall()
                return [self._message_public(conn, r) for r in rows]
            if before:
                rows = conn.execute(
                    "SELECT * FROM messages WHERE room_id=? AND id<?"
                    " ORDER BY id DESC LIMIT 100",
                    (room_id, before),
                ).fetchall()
            else:
                rows = conn.execute(
                    "SELECT * FROM messages WHERE room_id=?"
                    " ORDER BY id DESC LIMIT 100",
                    (room_id,),
                ).fetchall()
            return [self._message_public(conn, r) for r in reversed(rows)]

    def post_message(
        self,
        user: dict[str, Any],
        room_id: int,
        content: str,
        *,
        reply_to_id: int | None = None,
        client_msg_id: str | None = None,
    ) -> tuple[dict[str, Any], dict[str, Any], bool]:
        """Returns (room, message, created). Idempotent on client_msg_id."""
        content = str(content or "").strip()[:8000]
        if not content:
            raise StoreError(400, "内容不能为空")
        client_msg_id = (str(client_msg_id)[:64] or None) if client_msg_id else None
        with self._conn() as conn:
            room = self._require_member(conn, room_id, user["id"])
            if reply_to_id:
                ok = conn.execute(
                    "SELECT 1 FROM messages WHERE id=? AND room_id=?",
                    (int(reply_to_id), room_id),
                ).fetchone()
                if not ok:
                    raise StoreError(400, "引用的消息不在这个聊天里")
                reply_to_id = int(reply_to_id)
            if client_msg_id:  # idempotent retry / optimistic-send echo
                row = conn.execute(
                    "SELECT * FROM messages WHERE room_id=? AND sender_id=?"
                    " AND client_msg_id=?",
                    (room_id, user["id"], client_msg_id),
                ).fetchone()
                if row:
                    return dict(room), self._message_public(conn, row), False
            try:
                msg = self._insert_message(
                    conn, room_id, user["id"], user["display_name"], content,
                    reply_to_id=reply_to_id, client_msg_id=client_msg_id,
                )
            except sqlite3.IntegrityError:
                # Lost a race against the unique client_msg_id index.
                row = conn.execute(
                    "SELECT * FROM messages WHERE room_id=? AND sender_id=?"
                    " AND client_msg_id=?",
                    (room_id, user["id"], client_msg_id),
                ).fetchone()
                if row is None:
                    raise
                return dict(room), self._message_public(conn, row), False
        return dict(room), msg, True

    def search_messages(
        self, user: dict[str, Any], room_id: int, query: str
    ) -> list[dict[str, Any]]:
        q = str(query or "").strip()
        with self._conn() as conn:
            self._require_member(conn, room_id, user["id"])
            if not q:
                return []
            rows = conn.execute(
                "SELECT * FROM messages WHERE room_id=? AND recalled=0"
                " AND content LIKE ? ESCAPE '\\' ORDER BY id DESC LIMIT 50",
                (
                    room_id,
                    "%"
                    + q.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")
                    + "%",
                ),
            ).fetchall()
            return [self._message_public(conn, r) for r in rows]

    # -- files ---------------------------------------------------------
    def upload_file(
        self,
        user: dict[str, Any],
        room_id: int,
        name: str,
        mime: str,
        blob: bytes,
        *,
        sender_id: int | None = None,
        sender_name: str | None = None,
        content: str | None = None,
    ) -> dict[str, Any]:
        """Store a file blob plus its chat message; returns the message.

        ``sender_id=AGENT_USER_ID`` is used for agent-produced attachments.
        """
        name = Path(str(name or "file")).name[:120] or "file"
        mime = str(mime or "application/octet-stream").split(";")[0].strip().lower()
        if not re.fullmatch(r"[\w.+-]+/[\w.+-]+", mime):
            mime = "application/octet-stream"
        sid = user["id"] if sender_id is None else sender_id
        sname = user["display_name"] if sender_name is None else sender_name
        with self._conn() as conn:
            if sid != AGENT_USER_ID:
                self._require_member(conn, room_id, user["id"])
            else:
                self._room_row(conn, room_id)
            cur = conn.execute(
                "INSERT INTO files(room_id,uploader_id,name,mime,size,blob,created_at)"
                " VALUES(?,?,?,?,?,?,?)",
                (room_id, sid, name, mime, len(blob), blob, _now()),
            )
            file_id = _lastrowid(cur)
            msg = self._insert_message(
                conn, room_id, sid, sname,
                content if content is not None else f"上传了文件 {name}",
                kind="file", file_id=file_id,
            )
            conn.execute(
                "UPDATE files SET message_id=? WHERE id=?", (msg["id"], file_id)
            )
        return msg

    def download_file(
        self, user: dict[str, Any], file_id: int
    ) -> dict[str, Any]:
        with self._conn() as conn:
            row = conn.execute(
                "SELECT * FROM files WHERE id=?", (file_id,)
            ).fetchone()
            if not row:
                raise StoreError(404, "找不到这条内容")
            self._require_member(conn, row["room_id"], user["id"])
            if row["message_id"]:
                m = conn.execute(
                    "SELECT recalled FROM messages WHERE id=?", (row["message_id"],)
                ).fetchone()
                if m and m["recalled"]:
                    raise StoreError(410, "文件已被撤回")
            return {
                "name": row["name"], "mime": row["mime"],
                "blob": bytes(row["blob"]), "room_id": row["room_id"],
            }

    # -- room actions --------------------------------------------------
    def mark_read(
        self, user: dict[str, Any], room_id: int, message_id: int = 0
    ) -> int:
        with self._conn() as conn:
            self._require_member(conn, room_id, user["id"])
            last = int(message_id or 0) or conn.execute(
                "SELECT COALESCE(MAX(id),0) FROM messages WHERE room_id=?",
                (room_id,),
            ).fetchone()[0]
            conn.execute(
                "UPDATE members SET last_read_message_id=MAX(last_read_message_id,?),"
                " mentioned=0 WHERE room_id=? AND user_id=?",
                (last, room_id, user["id"]),
            )
        return int(last)

    def _require_owner(
        self, conn: sqlite3.Connection, room_id: int, user_id: int
    ) -> sqlite3.Row:
        room = self._require_member(conn, room_id, user_id)
        role = conn.execute(
            "SELECT role FROM members WHERE room_id=? AND user_id=?",
            (room_id, user_id),
        ).fetchone()[0]
        if room["kind"] != "group" or role != "owner":
            raise StoreError(403, "只有群主能做这个操作")
        return room

    def set_announcement(
        self, user: dict[str, Any], room_id: int, text: str
    ) -> str:
        text = str(text or "").strip()[:500]
        with self._conn() as conn:
            self._require_owner(conn, room_id, user["id"])
            conn.execute(
                "UPDATE rooms SET announcement=? WHERE id=?", (text, room_id)
            )
        return text

    def rename_room(self, user: dict[str, Any], room_id: int, title: str) -> str:
        title = str(title or "").strip()[:60]
        if not title:
            raise StoreError(400, "群名不能为空")
        with self._conn() as conn:
            self._require_owner(conn, room_id, user["id"])
            conn.execute("UPDATE rooms SET title=? WHERE id=?", (title, room_id))
        return title

    def kick_member(self, user: dict[str, Any], room_id: int, target_id: int) -> None:
        with self._conn() as conn:
            self._require_owner(conn, room_id, user["id"])
            if target_id == user["id"]:
                raise StoreError(400, "不能把自己移出群聊")
            cur = conn.execute(
                "DELETE FROM members WHERE room_id=? AND user_id=?",
                (room_id, target_id),
            )
            if not cur.rowcount:
                raise StoreError(404, "对方不在这个群里")

    def transfer_owner(
        self, user: dict[str, Any], room_id: int, target_id: int
    ) -> None:
        with self._conn() as conn:
            self._require_owner(conn, room_id, user["id"])
            ok = conn.execute(
                "SELECT 1 FROM members WHERE room_id=? AND user_id=?",
                (room_id, target_id),
            ).fetchone()
            if not ok:
                raise StoreError(404, "对方不在这个群里")
            conn.execute(
                "UPDATE members SET role='member' WHERE room_id=? AND user_id=?",
                (room_id, user["id"]),
            )
            conn.execute(
                "UPDATE members SET role='owner' WHERE room_id=? AND user_id=?",
                (room_id, target_id),
            )

    def leave_room(self, user: dict[str, Any], room_id: int) -> None:
        with self._conn() as conn:
            room = self._require_member(conn, room_id, user["id"])
            if room["kind"] != "group":
                raise StoreError(400, "只有群聊可以退出")
            role = conn.execute(
                "SELECT role FROM members WHERE room_id=? AND user_id=?",
                (room_id, user["id"]),
            ).fetchone()[0]
            others = conn.execute(
                "SELECT user_id FROM members WHERE room_id=? AND user_id!=?"
                " ORDER BY joined_at LIMIT 1",
                (room_id, user["id"]),
            ).fetchone()
            conn.execute(
                "DELETE FROM members WHERE room_id=? AND user_id=?",
                (room_id, user["id"]),
            )
            if role == "owner" and others:  # auto-transfer to earliest member
                conn.execute(
                    "UPDATE members SET role='owner' WHERE room_id=? AND user_id=?",
                    (room_id, others[0]),
                )

    # -- message actions -----------------------------------------------
    def recall_message(
        self, user: dict[str, Any], message_id: int
    ) -> tuple[int, dict[str, Any]]:
        """Returns (room_id, message)."""
        with self._conn() as conn:
            row = conn.execute(
                "SELECT * FROM messages WHERE id=?", (message_id,)
            ).fetchone()
            if not row:
                raise StoreError(404, "找不到这条内容")
            if row["sender_id"] != user["id"]:
                raise StoreError(403, "只能撤回自己发的消息")
            if row["recalled"]:
                raise StoreError(400, "这条消息已经撤回了")
            if _now() - row["created_at"] > RECALL_WINDOW_SECONDS:
                raise StoreError(400, "超过 2 分钟不能撤回")
            conn.execute(
                "UPDATE messages SET recalled=1 WHERE id=?", (message_id,)
            )
            room_id = row["room_id"]
            msg = self._message_public(
                conn,
                conn.execute(
                    "SELECT * FROM messages WHERE id=?", (message_id,)
                ).fetchone(),
            )
        return room_id, msg

    def toggle_reaction(
        self, user: dict[str, Any], message_id: int, emoji: str
    ) -> tuple[int, dict[str, Any]]:
        """Returns (room_id, message)."""
        emoji = str(emoji or "").strip()[:8]
        if not emoji:
            raise StoreError(400, "请选择一个表情")
        with self._conn() as conn:
            row = conn.execute(
                "SELECT * FROM messages WHERE id=?", (message_id,)
            ).fetchone()
            if not row:
                raise StoreError(404, "找不到这条内容")
            self._require_member(conn, row["room_id"], user["id"])
            exists = conn.execute(
                "SELECT 1 FROM reactions WHERE message_id=? AND user_id=? AND emoji=?",
                (message_id, user["id"], emoji),
            ).fetchone()
            if exists:
                conn.execute(
                    "DELETE FROM reactions WHERE message_id=? AND user_id=? AND emoji=?",
                    (message_id, user["id"], emoji),
                )
            else:
                conn.execute(
                    "INSERT INTO reactions VALUES(?,?,?,?)",
                    (message_id, user["id"], emoji, _now()),
                )
            msg = self._message_public(conn, row)
            room_id = row["room_id"]
        return room_id, msg


__all__ = [
    "AGENT_NAME",
    "AGENT_USER_ID",
    "GroupChatStore",
    "StoreError",
    "check_password",
    "hash_password",
    "user_public",
]
