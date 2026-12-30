from daisy.channels._manifest import field
from daisy.channels.contracts import ChannelSetupSpec
from daisy.channels.plugin import ChannelPlugin

SETUP_SPEC = ChannelSetupSpec(
    fields={
        "host": field(default="0.0.0.0"),
        "port": field("int", default=8766),
        "dbPath": field(default="~/.daisy/groupchat/groupchat.db"),
        "workspaceRoot": field(default="~/.daisy/workspace/groupchat-rooms"),
        "allowRegister": field("bool", default=True),
        "maxFileBytes": field("int", default=10 * 1024 * 1024),
        "streaming": field("bool", default=True),
    },
)

PLUGIN = ChannelPlugin(
    name="groupchat",
    display_name="GroupChat",
    runtime=f"{__package__}.runtime:GroupChatChannel",
    setup=SETUP_SPEC,
    webui="webui/index.ts",
)
