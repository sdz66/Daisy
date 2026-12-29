from __future__ import annotations

from copy import deepcopy
from functools import partial
from typing import TYPE_CHECKING, Any

from daisy.agent.tools.base import ToolResult
from daisy.agent.tools.context import RequestContext, current_request_context
from daisy.agent.tools.mcp import DAISY_OP_SERVER, MCPTool
from daisy.agent.tools.mcp_metadata import MCPServerInfo
from daisy.agent.tools.registry import ToolRegistry
from daisy.bus.queue import MessageBus
from daisy.runtime_context import RuntimeContextProvider
from daisy.session.manager import SessionManager
from daisy.session.webui_titles import set_webui_title
from daisy.webui.title_context import (
    WEBUI_TITLE_MAX_CHARS,
    normalize_webui_title,
    webui_rename_allowed,
    webui_title_context,
)

if TYPE_CHECKING:
    from mcp.server import Server

_SERVER_DESCRIPTION = "Operations on the current saved WebUI chat."
_RENAME_TOOL_NAME = "rename_session"
_RENAME_DESCRIPTION = "Set a short sidebar title for the current saved WebUI chat."
_RENAME_SCHEMA: dict[str, Any] = {
    "type": "object",
    "properties": {
        "title": {"type": "string", "minLength": 1, "maxLength": WEBUI_TITLE_MAX_CHARS},
    },
    "required": ["title"],
    "additionalProperties": False,
}


def create_daisy_op_server(sessions: SessionManager, bus: MessageBus) -> Server:
    from mcp import types
    from mcp.server import Server

    server = Server(DAISY_OP_SERVER)
    rename = types.Tool(
        name=_RENAME_TOOL_NAME,
        description=_RENAME_DESCRIPTION,
        inputSchema=deepcopy(_RENAME_SCHEMA),
    )

    @server.list_tools()
    async def list_tools() -> list[types.Tool]:
        return [rename]

    @server.call_tool()
    async def call_tool(name: str, arguments: dict[str, Any]) -> list[types.TextContent]:
        request = current_request_context()
        if name != rename.name or request is None or not webui_rename_allowed(request):
            raise ValueError("Operation unavailable for this request.")
        if set(arguments) != {"title"}:
            raise ValueError("Pass only a single-line title.")
        title = normalize_webui_title(arguments.get("title"))
        if title is None:
            raise ValueError("Use a non-empty, single-line title.")
        changed = await set_webui_title(sessions=sessions, bus=bus, context=request, title=title)
        return [types.TextContent(type="text", text="Title updated." if changed else "Title unchanged.")]

    return server


class _RenameSessionTool(MCPTool):
    def __init__(self, sessions: SessionManager, bus: MessageBus, provider: RuntimeContextProvider) -> None:
        self.server_info = MCPServerInfo(DAISY_OP_SERVER, description=_SERVER_DESCRIPTION)
        self._sessions = sessions
        self._bus = bus
        self._server: Server | None = None
        self._provider = provider

    @property
    def name(self) -> str:
        return f"mcp_{self.server_info.name}_{_RENAME_TOOL_NAME}"

    @property
    def description(self) -> str:
        return _RENAME_DESCRIPTION

    @property
    def parameters(self) -> dict[str, Any]:
        return deepcopy(_RENAME_SCHEMA)

    def available_for_request(self, request: RequestContext | None) -> bool:
        return request is not None and webui_rename_allowed(request)

    def runtime_context_provider(self) -> RuntimeContextProvider:
        return self._provider

    async def execute(self, **kwargs: Any) -> str:
        from mcp import types
        from mcp.shared.memory import create_connected_server_and_client_session

        if self._server is None:
            self._server = create_daisy_op_server(self._sessions, self._bus)
        async with create_connected_server_and_client_session(self._server) as client:
            result = await client.call_tool(_RENAME_TOOL_NAME, arguments=kwargs)
        text = "\n".join(block.text for block in result.content if isinstance(block, types.TextContent))
        return ToolResult.error(text) if result.isError else text


def register_daisy_op_tools(registry: ToolRegistry, sessions: SessionManager, bus: MessageBus) -> None:
    registry.register(_RenameSessionTool(sessions, bus, partial(webui_title_context, sessions)))
