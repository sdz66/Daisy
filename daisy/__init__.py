from typing import TYPE_CHECKING, Any

_FALLBACK_VERSION = "0.5.1"

if TYPE_CHECKING:
    from .agent.tools.context import RequestContext
    from .bus.runtime_events import SessionTurnPersisted
    from .daisy import (
        STREAM_EVENT_REASONING_COMPLETED,
        STREAM_EVENT_REASONING_DELTA,
        STREAM_EVENT_RUN_COMPLETED,
        STREAM_EVENT_RUN_FAILED,
        STREAM_EVENT_RUN_STARTED,
        STREAM_EVENT_TEXT_COMPLETED,
        STREAM_EVENT_TEXT_DELTA,
        STREAM_EVENT_TOOL_COMPLETED,
        STREAM_EVENT_TOOL_FAILED,
        STREAM_EVENT_TOOL_STARTED,
        STREAM_EVENT_TYPES,
        Daisy,
        LLMUsage,
        RunResult,
        RunStream,
        SessionInfo,
        SessionSnapshot,
        StreamEvent,
        StreamEventType,
    )
    from .runtime_context import RuntimeContextBlock, RuntimeContextProvider

    __version__: str


def _read_pyproject_version() -> str | None:
    import tomllib
    from pathlib import Path

    pyproject = Path(__file__).resolve().parent.parent / "pyproject.toml"
    if not pyproject.exists():
        return None
    data = tomllib.loads(pyproject.read_text(encoding="utf-8"))
    project = data.get("project", {})
    if project.get("name") != "daisy-ai":
        return None
    return project.get("version")


def _resolve_version() -> str:
    if version := _read_pyproject_version():
        return version
    from importlib.metadata import PackageNotFoundError
    from importlib.metadata import version as _pkg_version

    try:
        return _pkg_version("daisy-ai")
    except PackageNotFoundError:
        return _FALLBACK_VERSION


__logo__ = "🐈"

_LAZY_EXPORTS = {
    "Daisy": ".daisy",
    "LLMUsage": ".llm_usage.types",
    "RunStream": ".daisy",
    "RunResult": ".daisy",
    "RequestContext": ".agent.tools.context",
    "RuntimeContextBlock": ".runtime_context",
    "RuntimeContextProvider": ".runtime_context",
    "SessionInfo": ".daisy",
    "SessionSnapshot": ".daisy",
    "STREAM_EVENT_REASONING_COMPLETED": ".daisy",
    "STREAM_EVENT_REASONING_DELTA": ".daisy",
    "STREAM_EVENT_RUN_COMPLETED": ".daisy",
    "STREAM_EVENT_RUN_FAILED": ".daisy",
    "STREAM_EVENT_RUN_STARTED": ".daisy",
    "STREAM_EVENT_TEXT_COMPLETED": ".daisy",
    "STREAM_EVENT_TEXT_DELTA": ".daisy",
    "STREAM_EVENT_TOOL_COMPLETED": ".daisy",
    "STREAM_EVENT_TOOL_FAILED": ".daisy",
    "STREAM_EVENT_TOOL_STARTED": ".daisy",
    "STREAM_EVENT_TYPES": ".daisy",
    "StreamEvent": ".daisy",
    "StreamEventType": ".daisy",
    "SessionTurnPersisted": ".bus.runtime_events",
}


def __getattr__(name: str) -> Any:
    if name == "__version__":
        val = _resolve_version()
        globals()[name] = val
        return val
    module_path = _LAZY_EXPORTS.get(name)
    if module_path is None:
        raise AttributeError(f"module {__name__!r} has no attribute {name!r}")
    from importlib import import_module
    mod = import_module(module_path, __name__)
    val = getattr(mod, name)
    globals()[name] = val
    return val


__all__ = [
    "Daisy",
    "LLMUsage",
    "RunResult",
    "RequestContext",
    "RuntimeContextBlock",
    "RuntimeContextProvider",
    "RunStream",
    "SessionInfo",
    "SessionSnapshot",
    "STREAM_EVENT_REASONING_COMPLETED",
    "STREAM_EVENT_REASONING_DELTA",
    "STREAM_EVENT_RUN_COMPLETED",
    "STREAM_EVENT_RUN_FAILED",
    "STREAM_EVENT_RUN_STARTED",
    "STREAM_EVENT_TEXT_COMPLETED",
    "STREAM_EVENT_TEXT_DELTA",
    "STREAM_EVENT_TOOL_COMPLETED",
    "STREAM_EVENT_TOOL_FAILED",
    "STREAM_EVENT_TOOL_STARTED",
    "STREAM_EVENT_TYPES",
    "StreamEvent",
    "StreamEventType",
    "SessionTurnPersisted",
]
