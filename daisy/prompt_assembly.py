from daisy.agent.context import ContextBuilder
from daisy.channels.registry import make_reply_format_resolver
from daisy.config.schema import Config


def build_context_builder(config: Config, **local_formats: str) -> ContextBuilder:
    defaults = config.agents.defaults
    return ContextBuilder(
        config.workspace_path, timezone=defaults.timezone, disabled_skills=defaults.disabled_skills,
        reply_format_for=make_reply_format_resolver(**local_formats),
    )
