from __future__ import annotations

from importlib import import_module
from typing import TYPE_CHECKING, Any

if TYPE_CHECKING:
    from daisy.agent.tools.base import Schema, Tool, ToolResult, tool_parameters
    from daisy.agent.tools.context import ToolContext
    from daisy.agent.tools.loader import ToolLoader
    from daisy.agent.tools.registry import ToolRegistry
    from daisy.agent.tools.schema import (
        ArraySchema,
        BooleanSchema,
        IntegerSchema,
        NumberSchema,
        ObjectSchema,
        StringSchema,
        tool_parameters_schema,
    )


_EXPORTS = {
    "Schema": "daisy.agent.tools.base",
    "ArraySchema": "daisy.agent.tools.schema",
    "BooleanSchema": "daisy.agent.tools.schema",
    "IntegerSchema": "daisy.agent.tools.schema",
    "NumberSchema": "daisy.agent.tools.schema",
    "ObjectSchema": "daisy.agent.tools.schema",
    "StringSchema": "daisy.agent.tools.schema",
    "Tool": "daisy.agent.tools.base",
    "ToolContext": "daisy.agent.tools.context",
    "ToolLoader": "daisy.agent.tools.loader",
    "ToolResult": "daisy.agent.tools.base",
    "ToolRegistry": "daisy.agent.tools.registry",
    "tool_parameters": "daisy.agent.tools.base",
    "tool_parameters_schema": "daisy.agent.tools.schema",
}


def __getattr__(name: str) -> Any:
    module_name = _EXPORTS.get(name)
    if module_name is None:
        raise AttributeError(f"module {__name__!r} has no attribute {name!r}")
    value = getattr(import_module(module_name), name)
    globals()[name] = value
    return value


def __dir__() -> list[str]:
    return sorted(set(globals()) | set(_EXPORTS))


__all__ = [
    "Schema",
    "ArraySchema",
    "BooleanSchema",
    "IntegerSchema",
    "NumberSchema",
    "ObjectSchema",
    "StringSchema",
    "Tool",
    "ToolContext",
    "ToolLoader",
    "ToolResult",
    "ToolRegistry",
    "tool_parameters",
    "tool_parameters_schema",
]
