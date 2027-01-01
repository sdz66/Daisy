from __future__ import annotations

import ast
import subprocess
import sys
from pathlib import Path

from scripts.check_import_boundaries import IMPORT_RULES, Violation, find_violations


def test_import_boundary_rules_reject_forbidden_dependencies() -> None:
    for module in (
        "daisy.agent.loop",
        "daisy.session.state",
        "daisy.runtime_admission",
        "daisy.data_access",
        "daisy.installation_lock",
    ):
        assert find_violations("from daisy.update_service import UpdateService", module) == [
            Violation("update-policy-direction", "daisy.update_service.UpdateService", 1),
        ], module

    assert find_violations("from daisy.agent.loop import AgentLoop", "daisy.update_stop") == [
        Violation("update-domain", "daisy.agent.loop.AgentLoop", 1),
    ]
    assert find_violations("from daisy.gateway.runtime import GatewayRuntime", "daisy.update_stop") == []
    assert find_violations("from daisy.update_stop import watch_gateway_stop", "daisy.cli.gateway_runtime") == []
    assert find_violations("from daisy.cli.gateway_runtime import _run_gateway", "daisy.update_restart") == []
    assert find_violations("from daisy.agent.loop import AgentLoop", "daisy.update_restart") == [
        Violation("update-restart-adapter", "daisy.agent.loop.AgentLoop", 1),
    ]

    adapter_spellings = [
        ("import daisy.webui.metadata", "daisy.webui.metadata", 1),
        ("from daisy import webui", "daisy.webui", 1),
        ("from daisy.webui import metadata", "daisy.webui.metadata", 1),
        ("from .. import webui", "daisy.webui", 1),
        ("from ..webui import metadata", "daisy.webui.metadata", 1),
        ("def load():\n    from daisy.cli import gateway", "daisy.cli.gateway", 2),
        ("import importlib\nimportlib.import_module('daisy.webui.metadata')", "daisy.webui.metadata", 2),
        (
            "import importlib as modules\nmodules.import_module(name='daisy.webui.metadata')",
            "daisy.webui.metadata",
            2,
        ),
        (
            "from importlib import import_module as load\nload('..webui.metadata', __package__)",
            "daisy.webui.metadata",
            2,
        ),
        (
            "from importlib import import_module\nimport_module('..webui.metadata', package='daisy.agent')",
            "daisy.webui.metadata",
            2,
        ),
        ("__import__('daisy.webui.metadata')", "daisy.webui.metadata", 1),
        ("import builtins as imports\nimports.__import__('daisy.webui.metadata')", "daisy.webui.metadata", 2),
    ]
    for source, target, line in adapter_spellings:
        assert find_violations(source, "daisy.agent.loop") == [
            Violation("core-execution", target, line),
        ], source

    for source in (
        "from typing import TYPE_CHECKING as TC\nif TC:\n    from daisy.webui import metadata",
        "import typing as t\nif t.TYPE_CHECKING:\n    from daisy.webui import metadata",
    ):
        assert find_violations(source, "daisy.agent.runner") == [
            Violation("core-execution", "daisy.webui.metadata", 3),
        ], source

    for module, rule in (
        ("daisy.session.manager", "session-storage"),
        ("daisy.session.recovery", "session-storage"),
        ("daisy.session.sqlite_store", "session-storage"),
        ("daisy.session.sqlite_catalog", "session-storage"),
        ("daisy.session.sqlite_archive", "session-storage"),
        ("daisy.session.state", "session-storage"),
        ("daisy.cron.bound_runner", "cron-services"),
        ("daisy.triggers.local_runner", "trigger-services"),
        ("daisy.utils.restart", "core-utilities"),
        ("daisy.security.workspace_policy", "security-primitives"),
        ("daisy.agent.turn_delivery", "core-execution"),
        ("daisy.agent.tool_assembly", "core-execution"),
        ("daisy.channels.notification_routes", "channel-routing-contracts"),
        ("daisy.config.schema", "configuration-contracts"),
        ("daisy.agent.tools.cli_apps_config", "tool-configuration-contracts"),
        ("daisy.providers.generation", "shared-primitives"),
    ):
        assert find_violations("from daisy.cli import gateway", module) == [
            Violation(rule, "daisy.cli.gateway", 1),
        ], module

    for source, target in (
        ("from daisy.agent.tools.web_config import WebToolsConfig", "daisy.agent.tools.web_config.WebToolsConfig"),
        ("from daisy.agent.tools.shell_config import ExecToolConfig", "daisy.agent.tools.shell_config.ExecToolConfig"),
        ("from daisy.agent.tools.loader import ToolLoader", "daisy.agent.tools.loader.ToolLoader"),
        ("from daisy.agent.tools.runtime_control import AgentRuntimeControl", "daisy.agent.tools.runtime_control.AgentRuntimeControl"),
    ):
        assert find_violations(source, "daisy.agent.loop") == [
            Violation("core-execution-tool-config", target, 1),
        ], source

    for module, rule in (
        ("daisy.cron.bound_runner", "cron-services"),
        ("daisy.triggers.local_runner", "trigger-services"),
        ("daisy.utils.restart", "core-utilities"),
    ):
        assert find_violations("from daisy.webui import metadata", module) == [
            Violation(rule, "daisy.webui.metadata", 1),
        ], module

    assert find_violations("from daisy.config import schema", "daisy.utils.file_io") == [
        Violation("shared-primitives", "daisy.config.schema", 1),
    ]
    assert find_violations("from daisy.cli import gateway", "daisy.utils.file_io") == [
        Violation("core-utilities", "daisy.cli.gateway", 1),
        Violation("shared-primitives", "daisy.cli.gateway", 1),
    ]

    for dependency in (
        "daisy.bus.outbound_events.ProgressEvent",
        "daisy.command.router",
        "daisy.pairing.events.PairingChanged",
        "daisy.session.webui_turns.clear_websocket_turn_if_current",
        "daisy.webui.transcript.WebUITranscriptRecorder",
        "daisy.webui.outbound_wire.project_notification",
    ):
        mod, name = dependency.rsplit(".", 1)
        src = f"from {mod} import {name}\n"
        assert find_violations(src, "daisy.channels.websocket.runtime") == [
            Violation("websocket-transport", dependency, 1),
        ], dependency
        assert find_violations(src, "daisy.webui.outbound_delivery") == []

    for source in (
        "from daisy.config.schema import Base",
        "from ...config.schema import Base as ConfigBase",
    ):
        assert find_violations(source, "daisy.agent.tools.shell") == [
            Violation("tool-config-base", "daisy.config.schema.Base", 1),
        ]
    assert find_violations("from daisy.config_base import Base", "daisy.agent.tools.shell") == []


def test_allowed_runtime_and_configuration_dependencies() -> None:
    config_imports = (
        "from daisy.agent.tools.cli_apps_config import CliAppsToolConfig\n"
        "from daisy.agent.tools.filesystem_config import FileToolsConfig\n"
        "from daisy.agent.tools.image_generation_config import ImageGenerationToolConfig\n"
        "from daisy.agent.tools.shell_config import ExecToolConfig\n"
        "from daisy.agent.tools.speech_config import SpeechToolConfig\n"
        "from daisy.agent.tools.web_config import WebToolsConfig\n"
    )
    assert find_violations(config_imports, "daisy.config.schema") == []

    allowed_cases = [
        ("daisy.agent.loop", "from daisy.session.recovery import RecoveryAdmission"),
        ("daisy.agent.tools.filesystem", "from daisy.execution import files"),
        ("daisy.execution.files", "from os import scandir"),
        ("daisy.session.manager", "from daisy.providers.base import ProviderConversationState"),
        ("daisy.session.webui_turns", "from daisy.webui import transcript"),
        ("daisy.cli.gateway_runtime", "from daisy.agent.loop import AgentLoop"),
        ("daisy.channels.websocket.runtime", "from daisy.webui import inbound_commands"),
        ("daisy.agent.tools.cli_apps_config", "from daisy.config_base import Base"),
        ("daisy.agent.turn_delivery", "from daisy.channels.notification_routes import notification_metadata"),
        ("daisy.triggers.local_types", "from daisy.channels.notification_routes import notification_metadata"),
    ]
    for module, source in allowed_cases:
        assert find_violations(source, module) == [], f"{module}: {source}"


def test_cli_reports_violations_and_accepts_valid_config_imports(tmp_path: Path) -> None:
    repo_root = Path(__file__).resolve().parents[2]
    violation_cases = [
        ("daisy/agent/tools/search.py", "from os import scandir as entries", "file-tool-execution", "os.scandir", 1),
        ("daisy/agent/runner.py", "import daisy.webui.metadata", "core-execution", "daisy.webui.metadata", 1),
        (
            "daisy/agent/loop.py",
            "import importlib\nif importlib.import_module('daisy.webui.metadata'):\n    pass",
            "core-execution", "daisy.webui.metadata", 2,
        ),
        (
            "daisy/agent/loop.py",
            "if __import__('daisy.webui.metadata'):\n    pass",
            "core-execution", "daisy.webui.metadata", 1,
        ),
        ("daisy/session/manager.py", "from daisy.cli import gateway", "session-storage", "daisy.cli.gateway", 1),
        (
            "daisy/channels/notification_routes.py",
            "from daisy.channels.slack.runtime import SlackChannel",
            "channel-routing-contracts", "daisy.channels.slack.runtime.SlackChannel", 1,
        ),
        (
            "daisy/channels/notification_routes.py",
            "from daisy.agent.turn_delivery import TurnRoute",
            "channel-routing-contracts", "daisy.agent.turn_delivery.TurnRoute", 1,
        ),
        ("daisy/security/__init__.py", "from ..cli import gateway", "security-primitives", "daisy.cli.gateway", 1),
        (
            "daisy/channels/websocket/runtime.py",
            "import importlib as modules\nmodules.import_module('daisy.command.router')",
            "websocket-transport", "daisy.command.router", 2,
        ),
        (
            "daisy/agent/tools/shell.py",
            "from ...config.schema import Base as ConfigBase",
            "tool-config-base", "daisy.config.schema.Base", 1,
        ),
        (
            "daisy/channels/telegram/runtime.py",
            "from daisy.config.schema import Base",
            "tool-config-base", "daisy.config.schema.Base", 1,
        ),
        (
            "daisy/config/schema.py",
            "from daisy.agent.tools.shell import ExecTool",
            "configuration-contracts", "daisy.agent.tools.shell.ExecTool", 1,
        ),
        (
            "daisy/agent/tools/cli_apps_config.py",
            "from .cli_apps import CliAppsTool",
            "tool-configuration-contracts", "daisy.agent.tools.cli_apps.CliAppsTool", 1,
        ),
        (
            "daisy/agent/tools/web_config.py",
            "from daisy.config.schema import Config",
            "tool-configuration-contracts", "daisy.config.schema.Config", 1,
        ),
        (
            "daisy/providers/oauth_catalog_cache.py",
            "from daisy.providers import openai_codex_provider",
            "oauth-catalog-cache", "daisy.providers.openai_codex_provider", 1,
        ),
    ]
    for i, (relative, source, rule, target, line) in enumerate(violation_cases):
        case_dir = tmp_path / f"violation_{i}"
        path = case_dir / relative
        path.parent.mkdir(parents=True)
        path.write_text(source + "\n", encoding="utf-8")

        result = subprocess.run(
            [sys.executable, "-m", "scripts.check_import_boundaries", "--root", str(case_dir)],
            cwd=repo_root,
            capture_output=True,
            text=True,
            check=False,
        )
        assert result.returncode == 1, relative
        assert result.stderr.strip() == f"{relative}:{line}: [{rule}] must not import {target}"

    ok_dir = tmp_path / "valid_config"
    ok_path = ok_dir / "daisy/config/schema.py"
    ok_path.parent.mkdir(parents=True)
    ok_path.write_text("from daisy.agent.tools.cli_apps_config import CliAppsToolConfig\n", encoding="utf-8")
    ok_result = subprocess.run(
        [sys.executable, "-m", "scripts.check_import_boundaries", "--root", str(ok_dir)],
        cwd=repo_root,
        capture_output=True,
        text=True,
        check=False,
    )
    assert ok_result.returncode == 0, ok_result.stderr


def test_core_and_session_storage_do_not_load_adapters_at_runtime(tmp_path: Path) -> None:
    repo_root = Path(__file__).resolve().parents[2]
    session_probe = (
        "import json, sys\n"
        "from pathlib import Path\n"
        "import daisy.session.state\n"
        "from daisy.session.manager import SessionManager\n"
        f"SessionManager(Path({str(tmp_path)!r}))\n"
        "leaks = sorted(m for m in sys.modules if m.startswith(('daisy.webui', 'daisy.channels', 'daisy.cli', 'daisy.gateway')))\n"
        "print(json.dumps(leaks))\n"
    )
    session_result = subprocess.run(
        [sys.executable, "-c", session_probe],
        cwd=repo_root,
        capture_output=True,
        text=True,
        check=True,
    )
    assert session_result.stdout.strip() == "[]"

    loop_probe = (
        "import json, sys\n"
        "import daisy.agent.loop\n"
        "leaks = sorted(m for m in sys.modules if m.startswith('daisy.webui'))\n"
        "print(json.dumps(leaks))\n"
    )
    loop_result = subprocess.run(
        [sys.executable, "-c", loop_probe],
        cwd=repo_root,
        capture_output=True,
        text=True,
        check=True,
    )
    assert loop_result.stdout.strip() == "[]"


def _module_or_symbol_exists(repo_root: Path, dotted: str) -> bool:
    parts = dotted.split(".")
    for idx in range(len(parts), 0, -1):
        prefix = Path(*parts[:idx])
        candidate = (repo_root / prefix).with_suffix(".py")
        if not candidate.is_file():
            candidate = repo_root / prefix / "__init__.py"
        if not candidate.is_file():
            continue
        if idx == len(parts):
            return True
        if idx != len(parts) - 1:
            return False
        symbol = parts[-1]
        tree = ast.parse(candidate.read_text(encoding="utf-8"), filename=str(candidate))
        defined: set[str] = set()
        for node in tree.body:
            if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
                defined.add(node.name)
            elif isinstance(node, ast.Assign):
                for target in node.targets:
                    if isinstance(target, ast.Name):
                        defined.add(target.id)
            elif isinstance(node, ast.AnnAssign) and isinstance(node.target, ast.Name):
                defined.add(node.target.id)
            elif isinstance(node, ast.ImportFrom):
                for alias in node.names:
                    defined.add(alias.asname or alias.name)
        return symbol in defined
    return False


def test_import_boundary_rules_reference_existing_modules() -> None:
    repo_root = Path(__file__).resolve().parents[2]
    stale: list[str] = []
    for rule in IMPORT_RULES:
        for group, entries in (
            ("sources", rule.sources),
            ("forbidden", rule.forbidden),
            ("allowed_targets", rule.allowed_targets),
        ):
            for entry in entries:
                if not (entry == "daisy" or entry.startswith("daisy.")):
                    continue
                if not _module_or_symbol_exists(repo_root, entry):
                    stale.append(f"[{rule.name}] {group}: {entry}")
    assert not stale, "Stale daisy import boundary entries:\n" + "\n".join(stale)
