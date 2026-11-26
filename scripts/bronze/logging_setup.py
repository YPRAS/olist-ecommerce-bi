"""Shared logging configuration for the Bronze load scripts."""

import logging
from pathlib import Path


PROJECT_ROOT = Path(__file__).resolve().parents[2]
LOG_DIRECTORY = PROJECT_ROOT / "logs"
LOG_FILE = LOG_DIRECTORY / "bronze_load.log"


def configure_logging() -> None:
    """Send Bronze load events to the terminal and one log file.

    The logger is named ``bronze``. Each loader uses a child logger, so its
    messages reach these handlers without adding duplicate handlers on later
    runs in the same process.
    """
    logger = logging.getLogger("bronze")
    if logger.handlers:
        return

    LOG_DIRECTORY.mkdir(parents=True, exist_ok=True)
    logger.setLevel(logging.INFO)
    logger.propagate = False

    formatter = logging.Formatter(
        "%(asctime)s | %(levelname)s | %(name)s | %(message)s"
    )
    file_handler = logging.FileHandler(LOG_FILE, encoding="utf-8")
    file_handler.setFormatter(formatter)
    stream_handler = logging.StreamHandler()
    stream_handler.setFormatter(formatter)

    logger.addHandler(file_handler)
    logger.addHandler(stream_handler)
