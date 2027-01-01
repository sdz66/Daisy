from __future__ import annotations

from collections.abc import Callable
from functools import partial
from typing import TYPE_CHECKING

from loguru import logger

from daisy.agent.tools.context import ToolContext
from daisy.agent.tools.loader import ToolLoader
from daisy.agent.tools.runtime_control import AgentRuntimeControl
from daisy.agent.tools.session_messages import session_message_runtime_context
from daisy.session import turn_continuation

if TYPE_CHECKING:
    from daisy.agent.loop import AgentLoop
    from daisy.config.network import NetworkConfig
    from daisy.config.schema import ProvidersConfig, ToolsConfig
    from daisy.providers.factory import ProviderSnapshot


def register_default_tools(
    loop: AgentLoop,
    *,
    tools_config: ToolsConfig,
    network_config: NetworkConfig,
    provider_snapshot_loader: Callable[..., ProviderSnapshot] | None = None,
    providers_config: ProvidersConfig | None = None,
) -> None:
    loop.register_runtime_context_provider(session_message_runtime_context)
    runtime_control = AgentRuntimeControl(
        loop,
        runtime_resolver=loop.runtime_resolver,
        tools_config=tools_config,
    )
    loop.register_runtime_context_provider(runtime_control.workspace_context)
    loop.register_runtime_context_provider(
        partial(turn_continuation.iteration_limit_context, loop.sessions.state),
    )
    ctx = ToolContext(
        config=tools_config,
        network=network_config,
        workspace=str(loop.workspace),
        bus=loop.bus,
        cron_service=loop.cron_service,
        local_trigger_store=loop.local_trigger_store,
        exec_session_manager=loop.exec_session_manager,
        sessions=loop.sessions,
        provider_snapshot_loader=provider_snapshot_loader,
        providers_config=providers_config,
        timezone=loop.context.timezone or "UTC",
        workspace_sandbox=loop.workspace_scopes.sandbox_status,
        runtime_control=runtime_control,
        subagent_service=loop.subagents,
    )
    registered = ToolLoader().load(ctx, loop.tools)
    logger.info("Registered {} tools: {}", len(registered), registered)
