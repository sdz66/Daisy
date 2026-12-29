from __future__ import annotations

from daisy.providers.oauth_catalog_cache import (
    OAuthModelCatalogSnapshot as OAuthModelCatalogSnapshot,
)


def get_oauth_model_catalog(
    provider_name: str,
    *,
    proxy: str | None = None,
    refresh: bool = False,
) -> OAuthModelCatalogSnapshot:
    if provider_name == "openai_codex":
        from daisy.providers.openai_codex_provider import get_openai_codex_model_catalog

        return get_openai_codex_model_catalog(proxy, refresh=refresh)
    if provider_name == "xai_grok":
        from daisy.providers.xai_grok_provider import get_xai_grok_model_catalog

        return get_xai_grok_model_catalog(proxy, refresh=refresh)
    if provider_name == "github_copilot":
        from daisy.providers.github_copilot_provider import get_github_copilot_model_catalog

        return get_github_copilot_model_catalog(proxy, refresh=refresh)
    raise ValueError(f"OAuth model discovery is not available for {provider_name}")


def invalidate_oauth_model_catalog(provider_name: str) -> None:
    if provider_name == "openai_codex":
        from daisy.providers.openai_codex_provider import (
            invalidate_openai_codex_model_catalog,
        )

        invalidate_openai_codex_model_catalog()
    elif provider_name == "xai_grok":
        from daisy.providers.xai_grok_provider import invalidate_xai_grok_model_catalog

        invalidate_xai_grok_model_catalog()
    elif provider_name == "github_copilot":
        from daisy.providers.github_copilot_provider import (
            invalidate_github_copilot_model_catalog,
        )

        invalidate_github_copilot_model_catalog()
