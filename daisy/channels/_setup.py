from __future__ import annotations

from typing import TYPE_CHECKING

from daisy.channels.contracts import ChannelSetupSpec

if TYPE_CHECKING:
    from daisy.channels.plugin import ChannelPlugin


def channel_setup_spec(
    name: str,
    *,
    plugin: ChannelPlugin | None = None,
) -> ChannelSetupSpec | None:
    if plugin is None:
        from daisy.channels.registry import load_channel_plugin

        plugin = load_channel_plugin(name)
    return plugin.setup
