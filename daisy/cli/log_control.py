from loguru import logger

__all__ = ["_set_daisy_logs"]


def _set_daisy_logs(enabled: bool) -> None:
    if enabled:
        logger.enable("daisy")
    else:
        logger.disable("daisy")
