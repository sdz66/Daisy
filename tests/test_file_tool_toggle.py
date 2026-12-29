from types import SimpleNamespace

from daisy.agent.tools.context import ToolContext
from daisy.agent.tools.filesystem import FileToolsConfig, ReadFileTool
from daisy.agent.tools.loader import ToolLoader
from daisy.agent.tools.registry import ToolRegistry
from daisy.config.schema import Config, ToolsConfig

FILE_TOOL_NAMES = {
    "apply_patch",
    "find_files",
    "grep",
    "rg",
    "list_dir",
    "read_file",
    "write_file",
}


def test_file_tools_enabled_by_default():
    assert FileToolsConfig().enable is True
    assert Config().tools.file.enable is True


def test_file_tool_gate_follows_flag():
    cfg = ToolsConfig()
    cfg.file.enable = False
    assert ReadFileTool.enabled(SimpleNamespace(config=cfg)) is False
    assert ReadFileTool.enabled(SimpleNamespace(config=ToolsConfig())) is True


def test_file_tool_loader_skips_all_builtin_file_tools_when_disabled(tmp_path):
    cfg = ToolsConfig(file=FileToolsConfig(enable=False))
    ctx = ToolContext(
        config=cfg,
        workspace=str(tmp_path),
    )
    registry = ToolRegistry()

    ToolLoader().load(ctx, registry)

    assert FILE_TOOL_NAMES.isdisjoint(registry.tool_names)
