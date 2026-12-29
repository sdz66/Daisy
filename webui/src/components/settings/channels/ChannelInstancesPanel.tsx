import type { ReactNode } from "react";

import { channelApplyIssue } from "./channelApplyIssue";
import {
  configureChannel,
  disableDaisyFeature,
  enableDaisyFeature,
} from "@/lib/api";
import type { ChannelPluginPanelProps } from "@/channel-plugins/types";
import { useClient } from "@/providers/ClientProvider";
import {
  ChannelInstancesPanelView,
  type ChannelInstancesPanelViewProps,
} from "./ChannelInstancesPanelView";

type Props = Omit<ChannelInstancesPanelViewProps, "onToggleInstance" | "onSaveInstance"> & {
  onFeaturesUpdate: ChannelPluginPanelProps["onFeaturesUpdate"];
  renderView?: (props: ChannelInstancesPanelViewProps) => ReactNode;
};

export function ChannelInstancesPanel({ onFeaturesUpdate, renderView, ...props }: Props) {
  const { client } = useClient();
  const { feature } = props;
  const viewProps: ChannelInstancesPanelViewProps = {
    ...props,
    onToggleInstance: async (instance, checked) => {
      const payload = checked
        ? await enableDaisyFeature(client, feature.name, { instanceId: instance.id })
        : await disableDaisyFeature(client, feature.name, { instanceId: instance.id });
      onFeaturesUpdate(payload);
      return { applyIssue: channelApplyIssue(payload) };
    },
    onSaveInstance: async (instance, values) => {
      const payload = await configureChannel(client, feature.name, values, {
        enable: instance.enabled,
        instanceId: instance.id,
      });
      if (payload.daisy_features) onFeaturesUpdate(payload.daisy_features);
      return { applyIssue: channelApplyIssue(payload.daisy_features) };
    },
  };
  return renderView ? renderView(viewProps) : <ChannelInstancesPanelView {...viewProps} />;
}
