import type { DaisyFeaturesPayload } from "@/lib/types";

export function channelApplyIssue(payload?: DaisyFeaturesPayload): string | null {
  const action = payload?.last_action;
  return action && (action.ok === false || action.hot_reload === false) ? action.message : null;
}
