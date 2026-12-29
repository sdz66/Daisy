from collections.abc import Iterable
from typing import Any

from daisy.providers.base import LLMResponse
from daisy.providers.openai_compat_provider import OpenAICompatProvider


def parse_chunks(chunks: Iterable[Any]) -> LLMResponse:
    accumulator = OpenAICompatProvider._ChatStreamAccumulator(OpenAICompatProvider)
    for chunk in chunks:
        accumulator.add(chunk)
    return accumulator.finish()
