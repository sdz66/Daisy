from dataclasses import dataclass

from daisy.events import AgentEvent


@dataclass(frozen=True)
class PairingChanged(AgentEvent):
    pass
