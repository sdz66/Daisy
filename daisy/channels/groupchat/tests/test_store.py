from __future__ import annotations

import sqlite3
from pathlib import Path

import pytest

from daisy.channels.groupchat.store import GroupChatStore, StoreError


@pytest.fixture()
def store(tmp_path: Path) -> GroupChatStore:
    return GroupChatStore(tmp_path / "groupchat.db")


def _register(store: GroupChatStore, name: str) -> dict:
    return store.register(name, "secret1", name.title())


def test_register_login_and_private_agent_room(store: GroupChatStore) -> None:
    result = _register(store, "alice")
    assert result["user"]["username"] == "alice"
    assert result["token"]
    assert store.user_by_token(result["token"])["username"] == "alice"

    rooms = store.list_rooms(result["user"]["id"])
    assert [r["kind"] for r in rooms] == ["private_agent"]
    # New users land on a welcome message, not an empty room.
    welcome = store.list_messages(result["user"], rooms[0]["id"])
    assert len(welcome) == 1
    assert welcome[0]["sender_name"] == "daisy"
    assert "悄悄话" in welcome[0]["content"]

    with pytest.raises(StoreError) as exc:
        store.login("alice", "wrong-password")
    assert exc.value.status == 401
    assert store.login("alice", "secret1")["user"]["id"] == result["user"]["id"]

    with pytest.raises(StoreError) as exc:
        _register(store, "alice")
    assert exc.value.status == 409

    with pytest.raises(StoreError) as exc:
        store.register("bob", "secret1", allow_register=False)
    assert exc.value.status == 403

    store.logout(result["token"])
    assert store.user_by_token(result["token"]) is None


def test_group_flow_invite_mentions_read_reactions_search(store: GroupChatStore) -> None:
    alice = _register(store, "alice")["user"]
    bob = _register(store, "bob")["user"]
    carol = _register(store, "carol")["user"]

    room_id, welcome = store.create_room(alice, "小屋")
    assert welcome["sender_name"] == "daisy"

    # Non-member is forbidden everywhere.
    with pytest.raises(StoreError) as exc:
        store.list_messages(carol, room_id)
    assert exc.value.status == 403
    with pytest.raises(StoreError) as exc:
        store.post_message(carol, room_id, "hi")
    assert exc.value.status == 403

    invite = store.create_invite(alice, room_id)
    joined, join_msg = store.join_room(bob, invite["code"])
    assert joined["room_id"] == room_id
    assert join_msg is not None and "加入了群聊" in join_msg["content"]
    # Re-joining with the same code is a no-op (no extra join message).
    _, join_msg2 = store.join_room(bob, invite["code"])
    assert join_msg2 is None

    room, msg, created = store.post_message(
        alice, room_id, "@bob 看一下这个", client_msg_id="c-1"
    )
    assert created and msg["mentions"] == ["bob"]
    bob_rooms = {r["id"]: r for r in store.list_rooms(bob["id"])}
    assert bob_rooms[room_id]["mentioned"] is True
    assert bob_rooms[room_id]["unread"] >= 1

    # client_msg_id idempotency: same message back, not created again.
    _, again, created_again = store.post_message(
        alice, room_id, "@bob 看一下这个", client_msg_id="c-1"
    )
    assert not created_again and again["id"] == msg["id"]

    # Reply + reaction toggle.
    _, reply, _ = store.post_message(bob, room_id, "看到了", reply_to_id=msg["id"])
    assert reply["reply_to"]["id"] == msg["id"]
    _, reacted = store.toggle_reaction(bob, msg["id"], "👍")
    assert reacted["reactions"] == [
        {"emoji": "👍", "count": 1, "users": [bob["id"]]}
    ]
    _, unreacted = store.toggle_reaction(bob, msg["id"], "👍")
    assert unreacted["reactions"] == []

    # Read receipts clear unread/mentioned.
    store.mark_read(bob, room_id)
    bob_rooms = {r["id"]: r for r in store.list_rooms(bob["id"])}
    assert bob_rooms[room_id]["unread"] == 0
    assert bob_rooms[room_id]["mentioned"] is False
    messages = store.list_messages(alice, room_id)
    first = next(m for m in messages if m["id"] == msg["id"])
    assert bob["id"] in first["read_by"]

    # after= catch-up returns only newer messages.
    newer = store.list_messages(alice, room_id, after=msg["id"])
    assert [m["id"] for m in newer] == [reply["id"]]

    assert [m["id"] for m in store.search_messages(alice, room_id, "看一下")] == [
        msg["id"]
    ]


def test_recall_window_and_file_invalidation(store: GroupChatStore) -> None:
    alice = _register(store, "alice")["user"]
    room_id, _ = store.create_room(alice, "g")

    _, msg, _ = store.post_message(alice, room_id, "oops")
    _, recalled = store.recall_message(alice, msg["id"])
    assert recalled["recalled"] is True
    assert recalled["content"] == "撤回了一条消息"

    file_msg = store.upload_file(alice, room_id, "note.txt", "text/plain", b"hello")
    downloaded = store.download_file(alice, file_msg["file"]["id"])
    assert downloaded["blob"] == b"hello"
    store.recall_message(alice, file_msg["id"])
    with pytest.raises(StoreError) as exc:
        store.download_file(alice, file_msg["file"]["id"])
    assert exc.value.status == 410

    # Older than 2 minutes cannot be recalled.
    _, old, _ = store.post_message(alice, room_id, "old")
    with sqlite3.connect(store.db_path) as conn:
        conn.execute(
            "UPDATE messages SET created_at=created_at-1000 WHERE id=?", (old["id"],)
        )
    with pytest.raises(StoreError) as exc:
        store.recall_message(alice, old["id"])
    assert exc.value.status == 400


def test_group_admin_and_dm(store: GroupChatStore) -> None:
    alice = _register(store, "alice")["user"]
    bob = _register(store, "bob")["user"]
    room_id, _ = store.create_room(alice, "g")
    store.join_room(bob, store.create_invite(alice, room_id)["code"])

    with pytest.raises(StoreError) as exc:  # bob is not owner
        store.rename_room(bob, room_id, "new")
    assert exc.value.status == 403
    assert store.rename_room(alice, room_id, "新名字") == "新名字"
    assert store.set_announcement(alice, room_id, "公告") == "公告"

    store.transfer_owner(alice, room_id, bob["id"])
    store.kick_member(bob, room_id, alice["id"])
    with pytest.raises(StoreError) as exc:
        store.list_messages(alice, room_id)
    assert exc.value.status == 403

    # Owner leaving auto-transfers to the earliest remaining member.
    room2, _ = store.create_room(alice, "g2")
    store.join_room(bob, store.create_invite(alice, room2)["code"])
    store.leave_room(alice, room2)
    bob_rooms = {r["id"]: r for r in store.list_rooms(bob["id"])}
    assert bob_rooms[room2]["my_role"] == "owner"

    # No shared group left (kicked from g, left g2): bob is not listed
    # for alice and a new DM is refused, until they share a group again.
    assert [u["id"] for u in store.list_users(alice["id"])] == [alice["id"]]
    with pytest.raises(StoreError) as exc:
        store.open_dm(alice, bob["id"])
    assert exc.value.status == 403
    store.join_room(alice, store.create_invite(bob, room2)["code"])
    assert {u["id"] for u in store.list_users(alice["id"])} == {alice["id"], bob["id"]}

    dm_id, created = store.open_dm(alice, bob["id"])
    assert created
    dm_id2, created2 = store.open_dm(bob, alice["id"])
    assert dm_id2 == dm_id and not created2


def test_old_demo_db_migrates_in_place(tmp_path: Path) -> None:
    """A pre-migration demo DB (no announcement/recalled/... columns) opens."""
    db_path = tmp_path / "old.db"
    with sqlite3.connect(db_path) as conn:
        conn.executescript(
            """
            CREATE TABLE users(id INTEGER PRIMARY KEY, username TEXT UNIQUE NOT NULL,
              display_name TEXT NOT NULL, password_hash TEXT NOT NULL,
              color TEXT NOT NULL, created_at INTEGER NOT NULL);
            CREATE TABLE sessions(token TEXT PRIMARY KEY, user_id INTEGER NOT NULL,
              expires_at INTEGER NOT NULL);
            CREATE TABLE rooms(id INTEGER PRIMARY KEY, kind TEXT NOT NULL,
              title TEXT NOT NULL, created_by INTEGER, created_at INTEGER NOT NULL);
            CREATE TABLE members(room_id INTEGER NOT NULL, user_id INTEGER NOT NULL,
              role TEXT NOT NULL DEFAULT 'member', joined_at INTEGER NOT NULL,
              PRIMARY KEY(room_id,user_id));
            CREATE TABLE messages(id INTEGER PRIMARY KEY, room_id INTEGER NOT NULL,
              sender_id INTEGER NOT NULL, sender_name TEXT NOT NULL,
              kind TEXT NOT NULL DEFAULT 'text', content TEXT NOT NULL DEFAULT '',
              file_id INTEGER, created_at INTEGER NOT NULL);
            CREATE TABLE files(id INTEGER PRIMARY KEY, room_id INTEGER NOT NULL,
              message_id INTEGER, uploader_id INTEGER NOT NULL, name TEXT NOT NULL,
              mime TEXT NOT NULL, size INTEGER NOT NULL, blob BLOB NOT NULL,
              created_at INTEGER NOT NULL);
            CREATE TABLE invite_codes(code TEXT PRIMARY KEY, room_id INTEGER NOT NULL,
              created_by INTEGER NOT NULL, expires_at INTEGER NOT NULL,
              max_uses INTEGER NOT NULL DEFAULT 10, uses INTEGER NOT NULL DEFAULT 0);
            """
        )
    store = GroupChatStore(db_path)
    alice = _register(store, "alice")["user"]
    room_id, _ = store.create_room(alice, "g")
    _, msg, created = store.post_message(alice, room_id, "hi", client_msg_id="x")
    assert created and msg["client_msg_id"] == "x"
    assert store.list_rooms(alice["id"])
