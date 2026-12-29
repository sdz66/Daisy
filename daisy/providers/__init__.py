from __future__ import annotations

from importlib import import_module
from typing import TYPE_CHECKING

__all__ = [
    "LLMProvider",
    "LLMResponse",
    "LLMUsage",
    "AnthropicProvider",
    "OpenAICompatProvider",
    "OpenAICodexProvider",
    "XAIGrokProvider",
    "GitHubCopilotProvider",
    "AzureOpenAIProvider",
    "BedrockProvider",
]

_LAZY_IMPORTS = {
    "LLMProvider": ".base",
    "LLMResponse": ".base",
    "LLMUsage": ".base",
    "AnthropicProvider": ".anthropic_provider",
    "OpenAICompatProvider": ".openai_compat_provider",
    "OpenAICodexProvider": ".openai_codex_provider",
    "XAIGrokProvider": ".xai_grok_provider",
    "GitHubCopilotProvider": ".github_copilot_provider",
    "AzureOpenAIProvider": ".azure_openai_provider",
    "BedrockProvider": ".bedrock_provider",
}

if TYPE_CHECKING:
    from daisy.providers.anthropic_provider import AnthropicProvider
    from daisy.providers.azure_openai_provider import AzureOpenAIProvider
    from daisy.providers.base import LLMProvider, LLMResponse, LLMUsage
    from daisy.providers.bedrock_provider import BedrockProvider
    from daisy.providers.github_copilot_provider import GitHubCopilotProvider
    from daisy.providers.openai_codex_provider import OpenAICodexProvider
    from daisy.providers.openai_compat_provider import OpenAICompatProvider
    from daisy.providers.xai_grok_provider import XAIGrokProvider


def __getattr__(name: str):
    module_name = _LAZY_IMPORTS.get(name)
    if module_name is None:
        raise AttributeError(f"module {__name__!r} has no attribute {name!r}")
    module = import_module(module_name, __name__)
    return getattr(module, name)
