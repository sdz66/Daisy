from __future__ import annotations

import time
from pathlib import Path
from typing import TYPE_CHECKING, Any

import httpx

from daisy.agent.tools.base import Tool, ToolResult, tool_parameters
from daisy.agent.tools.schema import StringSchema, tool_parameters_schema
from daisy.agent.tools.speech_config import SpeechToolConfig

if TYPE_CHECKING:
    from daisy.agent.tools.context import ToolContext


@tool_parameters(
    tool_parameters_schema(
        text=StringSchema("Text to speak aloud.", min_length=1),
        voice=StringSchema("Optional voice id override."),
        required=["text"],
    )
)
class SpeechTool(Tool):
    config_key = "speech"

    @classmethod
    def config_cls(cls):
        return SpeechToolConfig

    @classmethod
    def enabled(cls, ctx: ToolContext) -> bool:
        return ctx.providers_config is not None and ctx.config.speech.enabled

    @classmethod
    def create(cls, ctx: ToolContext) -> Tool:
        provider = getattr(ctx.providers_config, ctx.config.speech.provider, None)
        return cls(
            workspace=ctx.workspace,
            config=ctx.config.speech,
            api_key=getattr(provider, "api_key", None),
            api_base=getattr(provider, "api_base", None) or "https://api.siliconflow.cn/v1",
        )

    def __init__(
        self,
        *,
        workspace: str | Path,
        config: SpeechToolConfig,
        api_key: str | None = None,
        api_base: str | None = None,
    ) -> None:
        self.workspace = Path(workspace).expanduser()
        self.config = config
        self.api_key = api_key
        self.api_base = (api_base or "https://api.siliconflow.cn/v1").rstrip("/")

    @property
    def name(self) -> str:
        return "speak"

    @property
    def description(self) -> str:
        return "Synthesize speech audio (mp3) from text and save it in the workspace. Returns the file path."

    async def execute(  # pyright: ignore[reportIncompatibleMethodOverride]
        self, text: str, voice: str | None = None, **kwargs: Any
    ) -> str:
        if not self.api_key:
            return ToolResult.error(f"Error: {self.config.provider} API key is not configured")
        body = {
            "model": self.config.model,
            "input": text,
            "voice": voice or self.config.voice,
            "response_format": "mp3",
        }
        try:
            async with httpx.AsyncClient(timeout=120) as client:
                response = await client.post(
                    f"{self.api_base}/audio/speech",
                    headers={"Authorization": f"Bearer {self.api_key}"},
                    json=body,
                )
                response.raise_for_status()
        except httpx.HTTPError as exc:
            return ToolResult.error(f"Error: speech synthesis failed: {exc}")
        out_dir = self.workspace / self.config.save_dir
        out_dir.mkdir(parents=True, exist_ok=True)
        out = out_dir / f"speech-{int(time.time())}.mp3"
        out.write_bytes(response.content)
        return f"Speech audio saved to {out} ({len(response.content)} bytes). Share it with a preview link."
