from __future__ import annotations

from importlib import import_module
from typing import TYPE_CHECKING, Any

if TYPE_CHECKING:
    from daisy.agent.context import ContextBuilder
    from daisy.agent.hook import (
        AgentHook,
        AgentHookContext,
        AgentRunHookContext,
        AgentTurnHookContext,
        AgentTurnHookFactory,
        CompositeHook,
    )
    from daisy.agent.loop import AgentLoop
    from daisy.agent.memory import MemoryStore
    from daisy.agent.skills import SkillsLoader


_EXPORTS = {
    "AgentHook": "daisy.agent.hook",
    "AgentHookContext": "daisy.agent.hook",
    "AgentRunHookContext": "daisy.agent.hook",
    "AgentTurnHookContext": "daisy.agent.hook",
    "AgentTurnHookFactory": "daisy.agent.hook",
    "AgentLoop": "daisy.agent.loop",
    "CompositeHook": "daisy.agent.hook",
    "ContextBuilder": "daisy.agent.context",
    "MemoryStore": "daisy.agent.memory",
    "SkillsLoader": "daisy.agent.skills",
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
    "AgentHook",
    "AgentHookContext",
    "AgentRunHookContext",
    "AgentTurnHookContext",
    "AgentTurnHookFactory",
    "AgentLoop",
    "CompositeHook",
    "ContextBuilder",
    "MemoryStore",
    "SkillsLoader",
]
