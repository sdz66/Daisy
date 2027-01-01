from daisy.config_base import Base


class SpeechToolConfig(Base):
    """Text-to-speech tool configuration."""
    enabled: bool = False
    provider: str = "siliconflow"
    model: str = "FunAudioLLM/CosyVoice2-0.5B"
    voice: str = "FunAudioLLM/CosyVoice2-0.5B:alex"
    save_dir: str = "generated"
