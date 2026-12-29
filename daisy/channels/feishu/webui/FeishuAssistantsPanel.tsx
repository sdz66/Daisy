import type { ChannelPluginPanelProps } from "@/channel-plugins/types";
import { ChannelInstancesPanel } from "@/components/settings/channels/ChannelInstancesPanel";
import {
  disableDaisyFeature,
  fetchDaisyFeatures,
  startChannelConnect,
} from "@/lib/api";
import type { DaisyChannelInstanceInfo } from "@/lib/types";
import { useClient } from "@/providers/ClientProvider";
import { FeishuAssistantsPanelView } from "./FeishuAssistantsPanelView";
import { FeishuConnectFlow } from "./FeishuConnectFlow";

export function FeishuAssistantsPanel({
  token,
  feature,
  connectRequestId = 0,
  onFeaturesUpdate,
  onBeforeCloseChange,
}: ChannelPluginPanelProps) {
  const { client } = useClient();

  const removeInstance = async (instance: DaisyChannelInstanceInfo) => {
    if (instance.enabled) {
      await disableDaisyFeature(client, "feishu", { instanceId: instance.id });
    }
    await startChannelConnect(client, "feishu", {
      operation: "remove",
      instance_id: instance.id,
    });
    onFeaturesUpdate(await fetchDaisyFeatures(token));
  };

  return <ChannelInstancesPanel
    feature={feature}
    onFeaturesUpdate={onFeaturesUpdate}
    onBeforeCloseChange={onBeforeCloseChange}
    renderView={(props) => <FeishuAssistantsPanelView
      {...props}
      connectRequestId={connectRequestId}
      onRemoveInstance={removeInstance}
      renderConnectFlow={(options) => <FeishuConnectFlow
        {...options}
        token={token}
        onFeaturesUpdate={onFeaturesUpdate}
      />}
    />}
  />;
}
