from __future__ import annotations

import asyncio
import json
from pathlib import Path

import pytest
from aiohttp import ClientSession, CookieJar, FormData

from daisy.bus.events import OutboundMessage
from daisy.bus.outbound_events import ProgressEvent, StreamedResponseEvent
from daisy.bus.queue import MessageBus
from daisy.channels.groupchat.runtime import GroupChatChannel


def _make_channel(tmp_path: Path, bus: MessageBus, **overrides) -> GroupChatChannel:
    config = {
        "enabled": True,
        "host": "127.0.0.1",
        "port": 0,
        "dbPath": str(tmp_path / "groupchat.db"),
        "workspaceRoot": str(tmp_path / "rooms"),
        "allowRegister": True,
    }
    config.update(overrides)
    return GroupChatChannel(config, bus)


async def _register(session: ClientSession, base: str, name: str) -> dict:
    async with session.post(
        f"{base}/api/register",
        json={"username": name, "password": "secret1", "display_name": name.title()},
    ) as resp:
        assert resp.status == 201, await resp.text()
        return await resp.json()


def _auth(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}


@pytest.mark.asyncio
async def test_api_smoke_agent_trigger_and_send_back(tmp_path: Path) -> None:
    bus = MessageBus()
    channel = _make_channel(tmp_path, bus)
    await channel.start()
    base = f"http://127.0.0.1:{channel.bound_port}"
    try:
        async with ClientSession(cookie_jar=CookieJar(unsafe=True)) as alice_s, ClientSession(cookie_jar=CookieJar(unsafe=True)) as bob_s, \
                ClientSession(cookie_jar=CookieJar(unsafe=True)) as carol_s:
            async with alice_s.get(f"{base}/health") as resp:
                assert resp.status == 200
                assert (await resp.json()) == {"ok": True}

            alice = await _register(alice_s, base, "alice")
            bob = await _register(bob_s, base, "bob")
            carol = await _register(carol_s, base, "carol")
            assert alice["token"]

            # Cookie auth (set by register) and Bearer auth both work.
            async with alice_s.get(f"{base}/api/me") as resp:
                assert (await resp.json())["user"]["username"] == "alice"
            async with bob_s.get(
                f"{base}/api/me", headers=_auth(bob["token"])
            ) as resp:
                assert (await resp.json())["user"]["username"] == "bob"

            # CORS preflight from the gateway webui origin.
            async with alice_s.options(
                f"{base}/api/rooms",
                headers={
                    "Origin": "http://127.0.0.1:8765",
                    "Access-Control-Request-Method": "POST",
                },
            ) as resp:
                assert resp.status == 204
                assert resp.headers["Access-Control-Allow-Origin"] == (
                    "http://127.0.0.1:8765"
                )
                assert resp.headers["Access-Control-Allow-Credentials"] == "true"

            async with alice_s.post(
                f"{base}/api/rooms", json={"title": "小屋"},
                headers=_auth(alice["token"]),
            ) as resp:
                assert resp.status == 201
                room_id = (await resp.json())["room_id"]

            async with alice_s.post(
                f"{base}/api/rooms/{room_id}/invite", json={},
                headers=_auth(alice["token"]),
            ) as resp:
                assert resp.status == 201
                code = (await resp.json())["code"]
            async with bob_s.post(
                f"{base}/api/rooms/join", json={"code": code},
                headers=_auth(bob["token"]),
            ) as resp:
                assert resp.status == 200
                assert (await resp.json())["room_id"] == room_id

            # Non-member gets 403 on messages / search / events.
            for url in (
                f"{base}/api/rooms/{room_id}/messages",
                f"{base}/api/rooms/{room_id}/search?q=hi",
                f"{base}/api/rooms/{room_id}/events",
            ):
                async with carol_s.get(url, headers=_auth(carol["token"])) as resp:
                    assert resp.status == 403, url

            # Plain group message does not trigger the agent.
            async with bob_s.post(
                f"{base}/api/rooms/{room_id}/messages",
                json={"content": "大家好", "client_msg_id": "b-1"},
                headers=_auth(bob["token"]),
            ) as resp:
                assert resp.status == 201
                body = await resp.json()
                assert body["agent_triggered"] is False
            assert bus.inbound_size == 0

            # Idempotent retry: same message, still no trigger.
            async with bob_s.post(
                f"{base}/api/rooms/{room_id}/messages",
                json={"content": "大家好", "client_msg_id": "b-1"},
                headers=_auth(bob["token"]),
            ) as resp:
                assert resp.status == 200
                retry = await resp.json()
                assert retry["message"]["id"] == body["message"]["id"]
                assert retry["agent_triggered"] is False
            assert bus.inbound_size == 0

            # @daisy triggers an inbound turn on the bus.
            async with alice_s.post(
                f"{base}/api/rooms/{room_id}/messages",
                json={"content": "@daisy 帮我看看", "client_msg_id": "a-1"},
                headers=_auth(alice["token"]),
            ) as resp:
                assert resp.status == 201
                assert (await resp.json())["agent_triggered"] is True
            inbound = await asyncio.wait_for(bus.consume_inbound(), timeout=5)
            assert inbound.channel == "groupchat"
            assert inbound.chat_id == f"room-{room_id}"
            assert inbound.session_key == f"groupchat:room-{room_id}"
            assert inbound.sender_id == str(alice["user"]["id"])
            assert "Alice" in inbound.content
            assert "帮我看看" in inbound.content
            assert str(tmp_path / "rooms" / str(room_id)) in inbound.content
            assert inbound.metadata["room_id"] == room_id
            assert inbound.metadata["sender_name"] == "Alice"
            assert inbound.metadata["workspace"] == str(
                tmp_path / "rooms" / str(room_id)
            )
            assert inbound.metadata["_wants_stream"] is True

            # Streaming delta + tool hint are broadcast-only, not persisted;
            # the final reply is persisted as a daisy message.
            await channel.send_delta(f"room-{room_id}", "正在", stream_id="s1")
            await channel.send(OutboundMessage(
                channel="groupchat", chat_id=f"room-{room_id}",
                content="exec: ls", event=ProgressEvent(
                    content="exec: ls", tool_hint=True,
                ),
            ))
            await channel.send(OutboundMessage(
                channel="groupchat", chat_id=f"room-{room_id}",
                content="看完了，没问题",
                event=StreamedResponseEvent(),
            ))
            async with alice_s.get(
                f"{base}/api/rooms/{room_id}/messages",
                headers=_auth(alice["token"]),
            ) as resp:
                messages = (await resp.json())["messages"]
            contents = [m["content"] for m in messages]
            assert "看完了，没问题" in contents
            assert "正在" not in contents and "exec: ls" not in contents
            daisy_msg = next(m for m in messages if m["content"] == "看完了，没问题")
            assert daisy_msg["sender_id"] == 0
            assert daisy_msg["sender_name"] == "daisy"

            # private_agent （悄悄话） messages always trigger.
            async with alice_s.get(
                f"{base}/api/rooms", headers=_auth(alice["token"])
            ) as resp:
                rooms = (await resp.json())["rooms"]
            private_id = next(
                r["id"] for r in rooms if r["kind"] == "private_agent"
            )
            async with alice_s.post(
                f"{base}/api/rooms/{private_id}/messages",
                json={"content": "悄悄话"},
                headers=_auth(alice["token"]),
            ) as resp:
                assert (await resp.json())["agent_triggered"] is True
            inbound = await asyncio.wait_for(bus.consume_inbound(), timeout=5)
            assert inbound.chat_id == f"room-{private_id}"
    finally:
        await channel.stop()


@pytest.mark.asyncio
async def test_upload_multipart_raw_and_sse(tmp_path: Path) -> None:
    bus = MessageBus()
    channel = _make_channel(tmp_path, bus)
    await channel.start()
    base = f"http://127.0.0.1:{channel.bound_port}"
    try:
        async with ClientSession(cookie_jar=CookieJar(unsafe=True)) as alice_s, ClientSession(cookie_jar=CookieJar(unsafe=True)) as bob_s:
            alice = await _register(alice_s, base, "alice")
            bob = await _register(bob_s, base, "bob")
            async with alice_s.post(
                f"{base}/api/rooms", json={"title": "g"},
                headers=_auth(alice["token"]),
            ) as resp:
                room_id = (await resp.json())["room_id"]
            async with alice_s.post(
                f"{base}/api/rooms/{room_id}/invite", json={},
                headers=_auth(alice["token"]),
            ) as resp:
                code = (await resp.json())["code"]
            async with bob_s.post(
                f"{base}/api/rooms/join", json={"code": code},
                headers=_auth(bob["token"]),
            ) as resp:
                assert resp.status == 200

            # Room SSE: bob subscribes, alice posts, bob receives it.
            sse_resp = await bob_s.get(
                f"{base}/api/rooms/{room_id}/events",
                headers=_auth(bob["token"]),
            )
            assert sse_resp.status == 200
            assert "text/event-stream" in sse_resp.headers["Content-Type"]
            try:
                async with alice_s.post(
                    f"{base}/api/rooms/{room_id}/messages",
                    json={"content": "sse hello"},
                    headers=_auth(alice["token"]),
                ) as resp:
                    assert resp.status == 201
                seen = []
                while not any(
                    e.get("type") == "message"
                    and e["message"]["content"] == "sse hello"
                    for e in seen
                ):
                    line = await asyncio.wait_for(
                        sse_resp.content.readline(), timeout=5
                    )
                    if line.startswith(b"data: "):
                        seen.append(json.loads(line[6:]))
            finally:
                sse_resp.close()

            # Multipart upload (new) + download + workspace sync.
            form = FormData()
            form.add_field(
                "file", b"file-bytes", filename="note.txt",
                content_type="text/plain",
            )
            async with alice_s.post(
                f"{base}/api/rooms/{room_id}/files", data=form,
                headers=_auth(alice["token"]),
            ) as resp:
                assert resp.status == 201, await resp.text()
                file_msg = (await resp.json())["message"]
            assert file_msg["file"]["name"] == "note.txt"
            assert (
                tmp_path / "rooms" / str(room_id) / "uploads" / "note.txt"
            ).read_bytes() == b"file-bytes"
            async with bob_s.get(
                f"{base}/api/files/{file_msg['file']['id']}",
                headers=_auth(bob["token"]),
            ) as resp:
                assert resp.status == 200
                assert await resp.read() == b"file-bytes"

            # Raw-body upload (demo service compat).
            async with alice_s.post(
                f"{base}/api/rooms/{room_id}/files?name=raw.bin",
                data=b"\x00\x01",
                headers={
                    **_auth(alice["token"]),
                    "Content-Type": "application/octet-stream",
                },
            ) as resp:
                assert resp.status == 201, await resp.text()
                assert (await resp.json())["message"]["file"]["name"] == "raw.bin"
    finally:
        await channel.stop()


@pytest.mark.asyncio
async def test_register_closed(tmp_path: Path) -> None:
    channel = _make_channel(tmp_path, MessageBus(), allowRegister=False)
    await channel.start()
    base = f"http://127.0.0.1:{channel.bound_port}"
    try:
        async with ClientSession(cookie_jar=CookieJar(unsafe=True)) as session:
            async with session.post(
                f"{base}/api/register",
                json={"username": "alice", "password": "secret1"},
            ) as resp:
                assert resp.status == 403
    finally:
        await channel.stop()


def test_manifest_and_config_defaults() -> None:
    from daisy.channels.groupchat.manifest import PLUGIN
    from daisy.channels.groupchat.runtime import GroupChatConfig

    assert PLUGIN.name == "groupchat"
    assert PLUGIN.runtime.endswith(":GroupChatChannel")
    assert PLUGIN.setup is not None
    fields = PLUGIN.setup.fields
    assert fields["port"].default == 8766
    assert fields["host"].default == "0.0.0.0"
    assert fields["allowRegister"].default is True

    config = GroupChatConfig.model_validate({"dbPath": "/tmp/x.db"})
    assert config.db_path == "/tmp/x.db"
    assert config.port == 8766 and config.streaming is True
    assert GroupChatChannel.default_config()["port"] == 8766
    assert GroupChatChannel.name == "groupchat"


@pytest.mark.asyncio
async def test_upload_then_mention_attaches_media(tmp_path: Path) -> None:
    """QA regression: uploaded image must reach the agent on next @daisy."""
    bus = MessageBus()
    channel = _make_channel(tmp_path, bus)
    await channel.start()
    base = f"http://127.0.0.1:{channel.bound_port}"
    try:
        async with ClientSession(cookie_jar=CookieJar(unsafe=True)) as session:
            alice = await _register(session, base, "alice")
            async with session.post(
                f"{base}/api/rooms", json={"title": "g"},
                headers=_auth(alice["token"]),
            ) as resp:
                room_id = (await resp.json())["room_id"]
            # Raw upload honours X-Filename (was saved as plain "file").
            async with session.post(
                f"{base}/api/rooms/{room_id}/files", data=b"\x89PNG",
                headers={
                    **_auth(alice["token"]),
                    "Content-Type": "image/png",
                    "X-Filename": "red.png",
                },
            ) as resp:
                assert resp.status == 201, await resp.text()
                assert (await resp.json())["message"]["file"]["name"] == "red.png"
            async with session.post(
                f"{base}/api/rooms/{room_id}/messages",
                json={"content": "@daisy 这是什么颜色"},
                headers=_auth(alice["token"]),
            ) as resp:
                assert (await resp.json())["agent_triggered"] is True
            inbound = await asyncio.wait_for(bus.consume_inbound(), timeout=5)
            assert "uploads/red.png" in inbound.content
            assert inbound.media and inbound.media[0].endswith("uploads/red.png")
    finally:
        await channel.stop()
