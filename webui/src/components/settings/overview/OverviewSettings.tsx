import {
  ChevronRight,
  ImageGenerationIcon,
  ModelsIcon,
  VoiceIcon,
  WebSearchIcon,
  type IconComponent,
} from "@/icons";
import { useContext, useEffect, useRef, useState, type ReactNode } from "react";
import { useTranslation } from "react-i18next";

import { HostNavigationContext } from "@/components/remote/HostSwitcher";
import { StarLink } from "@/components/StarPrompt";
import { AboutSettingsView } from "./AboutSettingsView";
import { VersionCheckRowView, type VersionInfoProps } from "./VersionCheckRowView";
import { DEFAULT_TRANSCRIPTION_SETTINGS } from "@/application/settings/editors/capabilities";
import type { SettingsSectionKey } from "@/components/settings/contracts";
import { settingsProviderConfigured } from "@/components/settings/shared/ModelControls";
import {
  SettingsGroup,
  SettingsSectionTitle,
} from "@/components/settings/shared/SettingsControls";
import { TokenUsageCard } from "@/components/settings/TokenUsageCard";
import { Avatar } from "@/components/groupchat/shared";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { groupchatApi, GroupchatError, type GcUser } from "@/lib/groupchat-api";
import { ProviderValueLogo } from "@/components/settings/shared/ProviderIcon";
import { providerDisplayLabel } from "@/lib/provider-brand";
import type { SettingsPayload } from "@/lib/types";
import { useUpdateFlow } from "@/providers/UpdateFlowProvider";
import { useVersionCheck } from "@/providers/VersionCheckProvider";

export { AppearanceSettingsView as AppearanceSettings } from "./AppearanceSettingsView";

export function OverviewSettings({
  settings,
  onSelectSection,
  onOpenGroupChat,
  usageCard,
}: {
  settings: SettingsPayload;
  onSelectSection: (section: SettingsSectionKey) => void;
  onOpenGroupChat?: () => void;
  usageCard?: ReactNode;
}) {
  const { t } = useTranslation();
  const tx = (key: string, fallback: string) => t(key, { defaultValue: fallback });
  const status = (enabled: boolean) => enabled
    ? tx("settings.values.enabled", "Enabled")
    : tx("settings.values.disabled", "Disabled");
  const { agent, image_generation: image } = settings;
  const transcription = settings.transcription ?? DEFAULT_TRANSCRIPTION_SETTINGS;
  const provider = agent.resolved_provider ?? agent.provider;
  const configured = settingsProviderConfigured(settings, provider);
  const preset = agent.model_preset === "default" ? null : agent.model_preset;
  const caption = configured
    ? [provider, preset].filter(Boolean).join(" ")
    : [providerDisplayLabel(settings.providers, provider), agent.model].filter(Boolean).join(" ")
      || tx("settings.byok.noConfiguredProviders", "No configured providers");

  function row(section: SettingsSectionKey, Icon: IconComponent, title: string,
    logoProvider: string, value: string, description?: string) {
    return (
      <button
        type="button"
        onClick={() => onSelectSection(section)}
        className="group flex min-h-[68px] w-full select-none items-center gap-3 px-4 py-3.5 text-left transition-[background-color,transform] duration-150 settings-hover first:rounded-t-panel last:rounded-b-panel focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring motion-safe:active:scale-[0.995] sm:px-5"
      >
        <span className="grid h-9 w-9 shrink-0 place-items-center rounded-control bg-muted text-foreground/82 transition-colors dark:bg-muted/70">
          <Icon className="h-4 w-4" aria-hidden />
        </span>
        <span className="min-w-0 flex-1">
          <span className="block text-[14px] font-medium leading-5 text-foreground">{title}</span>
          {description ? <span className="sr-only">{description}</span> : null}
        </span>
        <span className="ml-auto flex min-w-0 max-w-[48%] items-center gap-2">
          <ProviderValueLogo provider={logoProvider} surface="overview" />
          <span className="truncate text-right text-[13px] leading-5 text-muted-foreground">{value}</span>
          <ChevronRight
            className="h-4 w-4 shrink-0 text-muted-foreground/60 transition-transform duration-150 group-hover:translate-x-0.5 motion-reduce:transition-none"
            aria-hidden
          />
        </span>
      </button>
    );
  }

  return (
    <div className="settings-stack select-none">
      <section className="rounded-panel">
        {usageCard ?? (
          <TokenUsageCard
            usage={settings.usage}
            timeZone={agent.timezone}
            onOpenUsagePage={() => onSelectSection("usage")}
          />
        )}
      </section>

      <section>
        <SettingsSectionTitle>{tx("settings.sections.ai", "AI")}</SettingsSectionTitle>
        <SettingsGroup>
          {row("models", ModelsIcon, tx("settings.overview.model", "Current model"), provider,
            configured ? agent.model : tx("settings.values.notConfigured", "Not configured"), caption)}
        </SettingsGroup>
      </section>

      <section>
        <SettingsSectionTitle>{tx("settings.sections.capabilities", "Capabilities")}</SettingsSectionTitle>
        <SettingsGroup>
          {row("browser", WebSearchIcon, tx("settings.overview.webSearch", "Web search"),
            settings.web_search.provider, status(settings.web.enable))}
          {row("image", ImageGenerationIcon, tx("settings.overview.imageGeneration", "Image generation"),
            image.provider, status(image.enabled))}
          {row("voice", VoiceIcon, tx("settings.overview.voiceInput", "Voice input"),
            transcription.provider, status(transcription.enabled))}
        </SettingsGroup>
      </section>

      <GroupchatProfileSection onOpenGroupChat={onOpenGroupChat} />
    </div>
  );
}

/**
 * Groupchat account profile (avatar / display name), integrated as a section
 * of the original settings overview — not a separate page. Uses the existing
 * groupchat profile API; when no groupchat account is signed in on this
 * device it points to the original groupchat page to sign in there.
 */
function GroupchatProfileSection({ onOpenGroupChat }: { onOpenGroupChat?: () => void }) {
  const { t } = useTranslation();
  const [me, setMe] = useState<GcUser | null | undefined>(undefined);
  const [name, setName] = useState("");
  const [busy, setBusy] = useState(false);
  const [notice, setNotice] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const fileRef = useRef<HTMLInputElement>(null);

  useEffect(() => {
    let cancelled = false;
    groupchatApi.me()
      .then(user => { if (!cancelled) { setMe(user); setName(user?.display_name ?? ""); } })
      .catch(() => { if (!cancelled) setMe(null); });
    return () => { cancelled = true; };
  }, []);

  const run = async (action: () => Promise<GcUser>) => {
    setBusy(true);
    setError(null);
    setNotice(null);
    try {
      const user = await action();
      setMe(user);
      setName(user.display_name);
      setNotice(t("groupchat.saved"));
    } catch (err) {
      setError(err instanceof GroupchatError && err.message !== "network"
        ? err.message : t("groupchat.loadFailed"));
    } finally {
      setBusy(false);
    }
  };

  return (
    <section>
      <SettingsSectionTitle>{t("groupchat.title")}</SettingsSectionTitle>
      <SettingsGroup>
        {me === undefined ? (
          <div className="px-4 py-3.5 text-[13px] text-muted-foreground sm:px-5">…</div>
        ) : me === null ? (
          <div className="flex min-h-[68px] items-center gap-3 px-4 py-3.5 sm:px-5">
            <span className="min-w-0 flex-1">
              <span className="block text-[14px] font-medium leading-5 text-foreground">
                {t("groupchat.login")}
              </span>
              <span className="block text-[13px] leading-5 text-muted-foreground">
                {t("groupchat.loginSubtitle")}
              </span>
            </span>
            {onOpenGroupChat && (
              <Button type="button" size="sm" variant="outline" className="shrink-0"
                onClick={onOpenGroupChat}>
                {t("groupchat.navGroups")}
              </Button>
            )}
          </div>
        ) : (
          <div className="flex flex-col gap-3 px-4 py-3.5 sm:px-5">
            <div className="flex items-center gap-3">
              <Avatar
                name={me.display_name}
                color={me.color}
                size="lg"
                userId={me.id}
                hasAvatar={me.has_avatar}
                avatarVersion={me.avatar_updated_at}
              />
              <span className="min-w-0 flex-1">
                <span className="block truncate text-[14px] font-medium leading-5 text-foreground">
                  {me.display_name}
                </span>
                <span className="block truncate text-[13px] leading-5 text-muted-foreground">
                  @{me.username}
                </span>
              </span>
              <input
                ref={fileRef}
                type="file"
                accept="image/*"
                className="hidden"
                onChange={e => {
                  const file = e.target.files?.[0];
                  e.target.value = "";
                  if (file) void run(() => groupchatApi.uploadAvatar(file));
                }}
              />
              <Button type="button" size="sm" variant="outline" className="shrink-0"
                disabled={busy} onClick={() => fileRef.current?.click()}>
                {t("groupchat.changeAvatar")}
              </Button>
            </div>
            <label className="flex select-text flex-col gap-1.5 text-[13px] text-muted-foreground">
              {t("groupchat.displayName")}
              <span className="flex gap-2">
                <Input value={name} onChange={e => setName(e.target.value)} maxLength={40} />
                <Button type="button" size="sm" className="shrink-0 self-center"
                  disabled={busy || !name.trim() || name.trim() === me.display_name}
                  onClick={() => void run(() => groupchatApi.updateProfile(name.trim()))}>
                  {t("groupchat.confirm")}
                </Button>
              </span>
            </label>
            <p className="text-[13px] leading-5 text-muted-foreground">{t("groupchat.profileHint")}</p>
            {notice && <p role="status" className="text-[13px] text-emerald-600">{notice}</p>}
            {error && <p role="alert" className="text-[13px] text-destructive">{error}</p>}
          </div>
        )}
      </SettingsGroup>
    </section>
  );
}

export function AboutSettings({ settings, onRequestUpdate: requestUpdate }: { settings: SettingsPayload; onRequestUpdate?: () => void }) {
  const hostPicker = useContext(HostNavigationContext);
  const flow = useUpdateFlow();
  const onRequestUpdate = requestUpdate ?? flow.open;
  const currentVersion = settings.version?.current;
  const currentCommit = settings.version?.commit;
  const environment = settings.environment;
  const reportIssueUrl = new URL("https://github.com/HKUDS/daisy/issues/new");
  reportIssueUrl.searchParams.set("template", "bug_report.yml");
  const reportedVersion = [currentVersion, currentCommit && `(commit ${currentCommit})`]
    .filter(Boolean).join(" ");
  if (reportedVersion) reportIssueUrl.searchParams.set("version", reportedVersion);
  reportIssueUrl.searchParams.set("channel", "WebSocket");
  if (environment) {
    reportIssueUrl.searchParams.set("python_version", environment.python_version);
    const osName = environment.os === "Darwin" ? "macOS" : environment.os;
    const osVersion = [osName, environment.os_version].filter(Boolean).join(" ");
    reportIssueUrl.searchParams.set("os", environment.architecture
      ? `${osVersion} (${environment.architecture})` : osVersion);
  }
  if (settings.agent.model) reportIssueUrl.searchParams.set("model", settings.agent.model);
  const provider = settings.agent.resolved_provider || settings.agent.provider;
  if (provider) reportIssueUrl.searchParams.set("llm_provider", provider);
  reportIssueUrl.searchParams.set("browser", navigator.userAgent);
  reportIssueUrl.searchParams.set("connection", hostPicker?.kind === "embedded"
    ? "Remote host" : hostPicker ? "Local host" : "Direct WebUI");
  return <AboutSettingsView reportIssueUrl={reportIssueUrl.href}
    versionCheck={<VersionCheckRow currentVersion={currentVersion} currentCommit={currentCommit}
      onRequestUpdate={onRequestUpdate} hasPendingUpdate={flow.pending} />}
    starLink={<StarLink />} />;
}

function VersionCheckRow(props: VersionInfoProps) {
  const { checking, result, check, releaseStatus, canChangeChannel,
    changingChannel, channelError, changeChannel, installationMethod } = useVersionCheck();
  useEffect(() => { void check({ force: false }); }, [check]);

  return <VersionCheckRowView {...props}
    checking={checking} result={result} onCheck={() => void check()}
    installationMethod={installationMethod}
    releaseStatus={releaseStatus} canChangeChannel={canChangeChannel} changingChannel={changingChannel}
    channelError={channelError} onChangeChannel={changeChannel} />;
}
