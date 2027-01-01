"""Check direct Python imports against the gateway's ownership boundaries."""

from __future__ import annotations

import argparse
import ast
import sys
from dataclasses import dataclass
from importlib.util import resolve_name
from pathlib import Path


@dataclass(frozen=True)
class ImportEdge:
    target: str
    line: int


@dataclass(frozen=True)
class ImportRule:
    name: str
    sources: tuple[str, ...]
    forbidden: tuple[str, ...]
    allowed_targets: tuple[str, ...] = ()


@dataclass(frozen=True)
class Violation:
    rule: str
    target: str
    line: int


_ADAPTERS = (
    "daisy.channels",
    "daisy.cli",
    "daisy.gateway",
    "daisy.webui",
)

_TOOL_CONFIG_MODULES = (
    "daisy.agent.tools.cli_apps_config",
    "daisy.agent.tools.filesystem_config",
    "daisy.agent.tools.image_generation_config",
    "daisy.agent.tools.shell_config",
    "daisy.agent.tools.speech_config",
    "daisy.agent.tools.web_config",
)

IMPORT_RULES = (
    ImportRule(
        "update-policy-direction",
        ("daisy.agent", "daisy.session", "daisy.runtime_admission",
         "daisy.data_access", "daisy.installation_lock"),
        ("daisy.update_service", "daisy.update_plan", "daisy.update_jobs",
         "daisy.update_worker", "daisy.update_stop", "daisy.update_restart"),
    ),
    ImportRule(
        "update-domain",
        ("daisy.update_service", "daisy.update_plan", "daisy.update_jobs",
         "daisy.update_worker", "daisy.update_stop",
         "daisy.update_profiles", "daisy.update_handoff", "daisy.update_guidance"),
        ("daisy.agent", "daisy.session", "daisy.cli",
         "daisy.channels", "daisy.webui"),
    ),
    ImportRule(
        "update-restart-adapter",
        ("daisy.update_restart",),
        (*_ADAPTERS, "daisy.agent", "daisy.session"),
        allowed_targets=("daisy.gateway.runtime", "daisy.cli.gateway_runtime._run_gateway",
                         "daisy.cli.entry.configure_windows_console",
                         "daisy.cli.process_identity.set_cli_process_identity",
                         "daisy.cli.runtime_config._load_runtime_config"),
    ),
    ImportRule(
        "core-execution",
        (
            "daisy.agent.loop",
            "daisy.agent.runner",
            "daisy.agent.turn_delivery",
            "daisy.agent.tool_assembly",
        ),
        _ADAPTERS,
        allowed_targets=("daisy.channels.notification_routes",),
    ),
    ImportRule(
        "core-execution-tool-config",
        ("daisy.agent.loop", "daisy.agent.runner", "daisy.agent.turn_delivery"),
        (*_TOOL_CONFIG_MODULES, "daisy.agent.tools.loader", "daisy.agent.tools.runtime_control"),
    ),
    ImportRule(
        "process-execution",
        ("daisy.execution.processes", "daisy.execution._windows_job"),
        (*_ADAPTERS, "daisy.agent", "daisy.config", "daisy.security", "daisy.session"),
    ),
    ImportRule(
        "http-execution",
        ("daisy.execution.http",),
        (*_ADAPTERS, "daisy.agent", "daisy.config", "daisy.providers", "daisy.session"),
    ),
    ImportRule(
        "sandbox-execution",
        ("daisy.execution.sandbox",),
        (*_ADAPTERS, "daisy.agent", "daisy.config", "daisy.session"),
        allowed_targets=("daisy.config.paths.get_media_dir",),
    ),
    ImportRule(
        "channel-routing-contracts",
        ("daisy.channels.notification_routes",),
        ("daisy",),
    ),
    ImportRule(
        "session-storage",
        (
            "daisy.session.manager",
            "daisy.session.history",
            "daisy.session.history_visibility",
            "daisy.session.summary",
            "daisy.session.recovery",
            "daisy.session.turn_persistence",
            "daisy.session.sqlite_store",
            "daisy.session.sqlite_catalog",
            "daisy.session.sqlite_archive",
            "daisy.session.state",
        ),
        (*_ADAPTERS, "daisy.agent"),
    ),
    ImportRule(
        "cron-services",
        ("daisy.cron",),
        _ADAPTERS,
    ),
    ImportRule(
        "trigger-services",
        ("daisy.triggers",),
        _ADAPTERS,
        allowed_targets=("daisy.channels.notification_routes",),
    ),
    ImportRule(
        "core-utilities",
        ("daisy.utils",),
        _ADAPTERS,
    ),
    ImportRule(
        "security-primitives",
        ("daisy.security",),
        (*_ADAPTERS, "daisy.agent", "daisy.execution", "daisy.session"),
    ),
    ImportRule(
        "resource-execution",
        ("daisy.execution",),
        (*_ADAPTERS, "daisy.agent", "daisy.session"),
    ),
    ImportRule(
        "file-tool-execution",
        ("daisy.agent.tools.filesystem", "daisy.agent.tools.apply_patch",
         "daisy.agent.tools.search", "daisy.utils.file_edit_events"),
        ("daisy.security", "daisy.agent.tools.path_utils", "os", "shutil", "glob"),
    ),
    ImportRule(
        "websocket-transport",
        ("daisy.channels.websocket.runtime",),
        (
            "daisy.bus.outbound_events",
            "daisy.command",
            "daisy.runtime_context",
            "daisy.security.workspace_access",
            "daisy.pairing.events",
            "daisy.session.goal_state",
            "daisy.session.webui_turns",
            "daisy.webui.metadata",
            "daisy.webui.outbound_wire",
            "daisy.webui.transcript",
            "daisy.webui.cli_apps_api",
            "daisy.webui.forking",
            "daisy.webui.mcp_presets_api",
            "daisy.webui.sidebar_state",
            "daisy.webui.transcription_ws",
        ),
    ),
    ImportRule(
        "tool-config-base",
        ("daisy.agent.tools", "daisy.channels"),
        ("daisy.config.schema.Base",),
    ),
    ImportRule(
        "configuration-contracts",
        ("daisy.config", "daisy.config_base"),
        (*_ADAPTERS, "daisy.agent", "daisy.apps", "daisy.session"),
        allowed_targets=_TOOL_CONFIG_MODULES,
    ),
    ImportRule(
        "tool-configuration-contracts",
        _TOOL_CONFIG_MODULES,
        (*_ADAPTERS, "daisy.agent", "daisy.apps", "daisy.session", "daisy.config"),
        allowed_targets=_TOOL_CONFIG_MODULES,
    ),
    ImportRule(
        "shared-primitives",
        ("daisy.utils.file_io", "daisy.agent.skill_metadata", "daisy.providers.generation",
         "daisy.llm_usage.types", "daisy.session.automation_spec"),
        (*_ADAPTERS, "daisy.agent", "daisy.apps", "daisy.session", "daisy.config"),
    ),
    ImportRule(
        "oauth-catalog-cache",
        ("daisy.providers.oauth_catalog_cache",),
        ("daisy.providers.oauth_model_catalog", "daisy.providers.openai_codex_provider",
         "daisy.providers.github_copilot_provider", "daisy.providers.xai_grok_provider"),
    ),
)


def _within(name: str, prefix: str) -> bool:
    return name == prefix or name.startswith(prefix + ".")


def _qualified_name(node: ast.expr) -> str:
    if isinstance(node, ast.Name):
        return node.id
    if isinstance(node, ast.Attribute):
        return f"{_qualified_name(node.value)}.{node.attr}"
    return ""


def _argument(call: ast.Call, position: int, name: str) -> ast.expr | None:
    if len(call.args) > position:
        return call.args[position]
    return next((keyword.value for keyword in call.keywords if keyword.arg == name), None)


def _literal_string(node: ast.expr | None) -> str | None:
    if isinstance(node, ast.Constant) and isinstance(node.value, str):
        return node.value
    return None


class ImportCollector(ast.NodeVisitor):
    def __init__(self, tree: ast.Module, module: str, *, is_package: bool = False) -> None:
        self.package = module if is_package else module.rpartition(".")[0]
        self.edges: list[ImportEdge] = []
        self.import_module_calls: set[str] = set()
        self.builtin_import_calls = {"__import__"}
        for node in ast.walk(tree):
            if isinstance(node, ast.Import):
                for alias in node.names:
                    binding = alias.asname or alias.name
                    if alias.name == "importlib":
                        self.import_module_calls.add(f"{binding}.import_module")
                    elif alias.name == "builtins":
                        self.builtin_import_calls.add(f"{binding}.__import__")
            elif isinstance(node, ast.ImportFrom) and not node.level:
                for alias in node.names:
                    binding = alias.asname or alias.name
                    if node.module == "importlib" and alias.name == "import_module":
                        self.import_module_calls.add(binding)
                    elif node.module == "builtins" and alias.name == "__import__":
                        self.builtin_import_calls.add(binding)

    def _add(self, target: str, line: int) -> None:
        self.edges.append(ImportEdge(target, line))

    def visit_Import(self, node: ast.Import) -> None:
        for alias in node.names:
            self._add(alias.name, node.lineno)

    def visit_ImportFrom(self, node: ast.ImportFrom) -> None:
        module = node.module or ""
        if node.level:
            module = resolve_name("." * node.level + module, self.package)
        for alias in node.names:
            target = module if alias.name == "*" else f"{module}.{alias.name}"
            self._add(target, node.lineno)

    def visit_Call(self, node: ast.Call) -> None:
        name = _qualified_name(node.func)
        target = _literal_string(_argument(node, 0, "name"))
        if target is not None and name in self.import_module_calls:
            if target.startswith("."):
                package_arg = _argument(node, 1, "package")
                package = _literal_string(package_arg)
                if isinstance(package_arg, ast.Name) and package_arg.id == "__package__":
                    package = self.package
                if package is not None:
                    self._add(resolve_name(target, package), node.lineno)
            else:
                self._add(target, node.lineno)
        elif target is not None and name in self.builtin_import_calls:
            level = _argument(node, 4, "level")
            if level is None or (isinstance(level, ast.Constant) and level.value == 0):
                self._add(target, node.lineno)
        self.generic_visit(node)


def find_violations(
    source: str, module: str, *, is_package: bool = False,
) -> list[Violation]:
    tree = ast.parse(source, filename=module)
    collector = ImportCollector(tree, module, is_package=is_package)
    collector.visit(tree)
    violations: list[Violation] = []
    for rule in IMPORT_RULES:
        if not any(_within(module, prefix) for prefix in rule.sources):
            continue
        for edge in collector.edges:
            if any(_within(edge.target, prefix) for prefix in rule.allowed_targets):
                continue
            if any(_within(edge.target, prefix) for prefix in rule.forbidden):
                violations.append(Violation(rule.name, edge.target, edge.line))
    return violations


def check_repository(root: Path) -> tuple[int, list[str]]:
    checked = 0
    violations: list[str] = []
    for path in sorted((root / "daisy").rglob("*.py")):
        relative = path.relative_to(root)
        if "tests" in relative.parts:
            continue
        parts = relative.with_suffix("").parts
        is_package = parts[-1] == "__init__"
        module = ".".join(parts[:-1] if is_package else parts)
        if not any(
            _within(module, prefix) for rule in IMPORT_RULES for prefix in rule.sources
        ):
            continue
        checked += 1
        for violation in find_violations(
            path.read_text(encoding="utf-8"), module, is_package=is_package,
        ):
            violations.append(
                f"{relative.as_posix()}:{violation.line}: [{violation.rule}] "
                f"must not import {violation.target}"
            )
    return checked, violations


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--root", type=Path, default=Path(__file__).resolve().parents[1],
        help="repository root containing daisy/",
    )
    args = parser.parse_args()
    if not (args.root / "daisy").is_dir():
        parser.error(f"{args.root} does not contain daisy/")
    checked, violations = check_repository(args.root)
    if checked == 0:
        parser.error(f"{args.root} contains no protected Python modules")
    if violations:
        for violation in violations:
            print(violation, file=sys.stderr)
        return 1
    print(f"Import boundaries passed ({len(IMPORT_RULES)} rules, {checked} files).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
