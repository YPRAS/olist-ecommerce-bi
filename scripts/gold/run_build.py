"""Run a Gold SQL build inside one transaction."""

import logging
import os
import time
from pathlib import Path

import psycopg

from execute_sql import execute_sql_file
from logging_setup import configure_logging


def run_build(table_name: str, sql_paths: list[Path]) -> None:
    """Replace the requested Gold tables and roll back when a SQL check fails."""
    configure_logging()
    logger = logging.getLogger(f"gold.build_{table_name.split('.')[-1]}")
    started = time.perf_counter()
    logger.info("Build started: table=%s", table_name)
    connection = psycopg.connect(
        host=os.environ["PGHOST"],
        port=os.environ["PGPORT"],
        dbname=os.environ["PGDATABASE"],
        user=os.environ["PGUSER"],
        password=os.environ["PGPASSWORD"],
    )
    try:
        with connection.transaction():
            for sql_path in sql_paths:
                execute_sql_file(connection, sql_path)
        logger.info(
            "Build finished: table=%s duration_seconds=%.2f",
            table_name,
            time.perf_counter() - started,
        )
    except Exception:
        logger.exception("Build failed: table=%s", table_name)
        raise
    finally:
        connection.close()
