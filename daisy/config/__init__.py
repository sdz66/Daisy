from __future__ import annotations

from importlib import import_module
from typing import TYPE_CHECKING, Any

if TYPE_CHECKING:
    from daisy.config.errors import ConfigIssue, ConfigLoadError
    from daisy.config.loader import get_config_path, load_config
    from daisy.config.paths import (
        get_cli_history_path,
        get_cron_dir,
        get_data_dir,
        get_media_dir,
        get_runtime_subdir,
        get_webui_dir,
        get_workspace_path,
        is_default_workspace,
    )
    from daisy.config.schema import Config


_EXPORTS = {
    "Config": "daisy.config.schema",
    "ConfigIssue": "daisy.config.errors",
    "ConfigLoadError": "daisy.config.errors",
    "load_config": "daisy.config.loader",
    "get_config_path": "daisy.config.loader",
    "get_data_dir": "daisy.config.paths",
    "get_runtime_subdir": "daisy.config.paths",
    "get_media_dir": "daisy.config.paths",
    "get_cron_dir": "daisy.config.paths",
    "get_webui_dir": "daisy.config.paths",
    "get_workspace_path": "daisy.config.paths",
    "is_default_workspace": "daisy.config.paths",
    "get_cli_history_path": "daisy.config.paths",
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
    "Config",
    "ConfigIssue",
    "ConfigLoadError",
    "load_config",
    "get_config_path",
    "get_data_dir",
    "get_runtime_subdir",
    "get_media_dir",
    "get_cron_dir",
    "get_webui_dir",
    "get_workspace_path",
    "is_default_workspace",
    "get_cli_history_path",
]
