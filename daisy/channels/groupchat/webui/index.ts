import type { ChannelUiContribution } from "@/channel-plugins/types";

// Placeholder contribution: the groupchat chat UI itself is built in the
// main webui (talking to this channel's HTTP API on port 8766); this entry
// only exposes the channel's settings fields in the channels list.
export default {
  presentation: {
    displayName: "GroupChat",
    initials: "GC",
    color: "#3AA655",
    setup: {
      mode: "credentials",
      fields: [
        { key: "channels.groupchat.host", section: "connection" },
        { key: "channels.groupchat.port", section: "connection" },
        { key: "channels.groupchat.allowRegister", section: "access" },
        { key: "channels.groupchat.streaming", section: "behavior", control: "switch" },
        { key: "channels.groupchat.dbPath", section: "advanced" },
        { key: "channels.groupchat.workspaceRoot", section: "advanced" },
        { key: "channels.groupchat.maxFileBytes", section: "advanced" },
      ],
    },
  },
} satisfies ChannelUiContribution;
