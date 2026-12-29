import type { ComponentType } from "react";

import type { ChannelPresentation } from "@/channel-plugins/catalog";
import type {
  DaisyFeatureInfo,
  DaisyFeaturesPayload,
} from "@/lib/types";

type ChannelFeatureActionOptions = {
  confirmed?: boolean;
  installOnly?: boolean;
};

export type ChannelFeatureAction = (
  action: "enable" | "disable",
  name: string,
  options?: ChannelFeatureActionOptions,
) => void;

export type ChannelPluginPanelProps = {
  connectRequestId?: number;
  token: string;
  feature: DaisyFeatureInfo;
  actionKey: string | null;
  onAction: ChannelFeatureAction;
  onFeaturesUpdate: (payload: DaisyFeaturesPayload) => void;
  onConfigureMcp?: (name: string) => void;
  onBeforeCloseChange?: (handler: (() => Promise<boolean>) | null) => void;
};

export type ChannelPluginConnectFlowProps = {
  token: string;
  feature: DaisyFeatureInfo;
  idleLabel?: string;
  connectRequestId?: number;
  manualOpen?: boolean;
  onOpenAdvanced?: () => void;
  onFeaturesUpdate: (payload: DaisyFeaturesPayload) => void;
};

type ChannelPluginHelpProps = {
  feature: DaisyFeatureInfo;
};

export type ChannelUiContribution = {
  presentation: ChannelPresentation;
  aliases?: Record<string, Partial<ChannelPresentation>>;
  Panel?: ComponentType<ChannelPluginPanelProps>;
  HelpContent?: ComponentType<ChannelPluginHelpProps>;
  ConnectFlow?: ComponentType<ChannelPluginConnectFlowProps>;
};

export type RegisteredChannelUiContribution = {
  channel: string;
  webui: string;
  contribution: ChannelUiContribution;
};
