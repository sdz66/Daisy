import { useTranslation } from "react-i18next";

import { GlassCard } from "@/components/liquid-glass/glass-card";
import { GlassLayer, GlassStyles } from "@/components/liquid-glass/glass-layer";
import { FolderOpen, FullAccessIcon, RestrictedAccessIcon, Sparkles, Terminal, type IconComponent } from "@/icons";
import type { WorkspaceScopePayload } from "@/lib/types";
import { projectNameFromPath } from "@/lib/workspace";
import { cn } from "@/lib/utils";

interface MobileWelcomeProps {
  scope: WorkspaceScopePayload | null;
  onSuggestion: (text: string) => void;
}

interface Suggestion {
  key: string;
  icon: IconComponent;
  label: string;
}

/**
 * Narrow-screen landing shown in place of the empty transcript on a new topic.
 * Built from the Liquid Glass kit: frosted GlassCard surfaces over a quiet stage of
 * plain colour discs, and GlassLayer buttons that swell under the pointer.
 */
export function MobileWelcome({ scope, onSuggestion }: MobileWelcomeProps) {
  const { t } = useTranslation();
  const projectPath = scope?.project_path ?? "";
  const projectName = scope?.project_name || projectNameFromPath(projectPath);
  const fullAccess = scope?.access_mode === "full";
  const suggestions: Suggestion[] = [
    { key: "files", icon: FolderOpen, label: t("mobileHome.suggestFiles") },
    { key: "project", icon: Sparkles, label: t("mobileHome.suggestProject") },
    { key: "script", icon: Terminal, label: t("mobileHome.suggestScript") },
  ];

  return (
    <div data-testid="mobile-welcome" className="relative isolate flex w-full max-w-[22rem] flex-col items-center gap-5 px-1 text-center">
      <GlassStyles />
      <div aria-hidden className="pointer-events-none absolute inset-0 -z-10">
        <span className="absolute -left-6 top-8 h-36 w-36 rounded-full bg-[#8ED8F8]/55 dark:bg-[#1F6FC7]/35" />
        <span className="absolute -right-8 top-28 h-48 w-48 rounded-full bg-[#FFE27C]/65 dark:bg-[#B58F1F]/30" />
        <span className="absolute -bottom-4 left-6 h-32 w-32 rounded-full bg-[#57B3EE]/35 dark:bg-[#1A5FAF]/40" />
      </div>

      <div className="flex flex-col items-center gap-3">
        <GlassCard className="flex h-16 w-16 items-center justify-center rounded-[1.25rem] border border-black/10 bg-white/60 text-foreground shadow-sm backdrop-blur-md dark:border-white/15 dark:bg-white/10 dark:text-white">
          <img src="/brand/daisy_mark.svg" alt="" className="h-9 w-9 shrink-0 select-none object-contain" draggable={false} />
        </GlassCard>
        <div className="space-y-1">
          <h2 className="text-[1.375rem] font-semibold leading-7 tracking-[-0.01em] text-foreground">
            {t("mobileHome.greeting")}
          </h2>
          <p className="mx-auto max-w-[19rem] text-ui text-muted-foreground">
            {t("mobileHome.subtitle")}
          </p>
        </div>
      </div>

      {scope && (
        <GlassCard
          data-testid="mobile-welcome-workspace"
          className="w-full rounded-[1.375rem] border border-black/10 bg-white/55 px-4 py-3.5 text-left text-foreground shadow-[0_12px_32px_-20px_rgb(0_0_0/0.35)] backdrop-blur-md dark:border-white/15 dark:bg-white/10 dark:text-white"
        >
          <div className="flex items-center justify-between gap-2">
            <span className="text-ui-micro tracking-wide text-muted-foreground">
              {t("mobileHome.workspace")}
            </span>
            <span className={cn(
              "inline-flex shrink-0 items-center gap-1 rounded-full bg-white/55 px-2 py-0.5 text-ui-micro font-medium text-muted-foreground ring-1 ring-black/[0.06] dark:bg-white/10 dark:ring-white/10",
              fullAccess && "text-foreground/75 dark:text-white/85",
            )}>
              {fullAccess
                ? <FullAccessIcon className="h-3 w-3" aria-hidden />
                : <RestrictedAccessIcon className="h-3 w-3" aria-hidden />}
              {fullAccess
                ? t("thread.composer.workspace.full")
                : t("thread.composer.workspace.default")}
            </span>
          </div>
          <div className="mt-2.5 flex items-center gap-2.5">
            <span className="flex h-9 w-9 shrink-0 items-center justify-center rounded-control bg-white/55 text-muted-foreground ring-1 ring-black/[0.05] dark:bg-white/10 dark:ring-white/10">
              <FolderOpen className="h-4 w-4" aria-hidden />
            </span>
            <div className="min-w-0 flex-1">
              <p className="truncate text-[0.9375rem] font-medium leading-5 text-foreground">
                {projectName}
              </p>
              <p className="truncate text-ui-micro font-normal leading-4 text-muted-foreground/85" title={projectPath}>
                {projectPath}
              </p>
            </div>
          </div>
        </GlassCard>
      )}

      <div className="flex w-full flex-col gap-2">
        {suggestions.map(({ key, icon: Icon, label }) => (
          <button
            key={key}
            type="button"
            data-glass-host=""
            onClick={() => onSuggestion(label)}
            className="flex min-h-12 w-full touch-target items-center gap-3 rounded-[1.125rem] border border-black/10 bg-white/60 px-4 py-3 text-left text-ui font-medium text-foreground shadow-sm backdrop-blur-md transition-colors motion-reduce:transition-none focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring dark:border-white/15 dark:bg-white/10 dark:text-white [&_svg]:size-4 [&_svg]:shrink-0"
          >
            <GlassLayer material="clear" surface="hybrid" pull={false} />
            <Icon className="text-[var(--style-accent,#1A5FAF)] dark:text-[#57B3EE]" aria-hidden />
            <span className="min-w-0 flex-1 truncate">{label}</span>
          </button>
        ))}
      </div>
    </div>
  );
}
