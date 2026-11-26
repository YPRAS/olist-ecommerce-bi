"""Load the raw Olist products CSV into bronze.olist_products.

Source values stay text. Each run stages the CSV in a temporary table, requires
the expected row count, and then replaces the Bronze rows in that same
transaction. A wrong count leaves the existing Bronze rows unchanged.
"""

import csv
import logging
import os
import time
from pathlib import Path

import psycopg

from audit_log import finish_run, safe_error_message, start_run
from logging_setup import configure_logging


logger = logging.getLogger(f"bronze.{Path(__file__).stem}")


SOURCE_FILE = Path("data/source/olist/olist_products_dataset.csv")
FILE_NAME = SOURCE_FILE.name
TARGET_TABLE = "bronze.olist_products"
STAGE_TABLE = "products_stage"
EXPECTED_ROWS = 32951
BATCH_SIZE = 5000
SOURCE_COLUMNS = [
    "product_id",
    "product_category_name",
    "product_name_lenght",
    "product_description_lenght",
    "product_photos_qty",
    "product_weight_g",
    "product_length_cm",
    "product_height_cm",
    "product_width_cm",
]


def stage_insert_sql() -> str:
    """Build the parameterized insert for the temporary staging table."""
    columns = ", ".join(SOURCE_COLUMNS)
    placeholders = ", ".join(["%s"] * (len(SOURCE_COLUMNS) + 2))
    return f"""
        INSERT INTO {STAGE_TABLE} (
            {columns},
            source_file_name,
            source_row_number
        )
        VALUES ({placeholders})
    """


def main() -> None:
    """Replace the Bronze products table from the current CSV."""
    configure_logging()
    started = time.perf_counter()
    logger.info("Load started: file=%s table=%s", FILE_NAME, TARGET_TABLE)
    try:
        _load_source_file(started)
    except (RuntimeError, ValueError) as error:
        logger.error(
            "Load stopped: file=%s table=%s reason=%s",
            FILE_NAME,
            TARGET_TABLE,
            error,
        )
        raise
    except Exception:
        logger.exception("Load failed: file=%s table=%s", FILE_NAME, TARGET_TABLE)
        raise


def _load_source_file(started: float) -> None:
    """Stage the source file, replace the Bronze rows, and audit the run."""
    connection = psycopg.connect(
        host=os.environ["PGHOST"],
        port=os.environ["PGPORT"],
        dbname=os.environ["PGDATABASE"],
        user=os.environ["PGUSER"],
        password=os.environ["PGPASSWORD"],
    )
    run_id = None
    try:
        run_id = start_run(connection, FILE_NAME, TARGET_TABLE)
        with connection.transaction():
            rows_read = _stage_and_replace(connection)
        finish_run(
            connection,
            run_id,
            "succeeded",
            rows_read,
            rows_read,
            None,
        )
        logger.info(
            "Load finished: file=%s table=%s rows_read=%s rows_loaded=%s "
            "duration_seconds=%.2f",
            FILE_NAME,
            TARGET_TABLE,
            rows_read,
            rows_read,
            time.perf_counter() - started,
        )

    except Exception as error:
        connection.rollback()
        if run_id is not None:
            status = (
                "stopped"
                if isinstance(error, (RuntimeError, ValueError))
                else "failed"
            )
            finish_run(
                connection,
                run_id,
                status,
                None,
                None,
                safe_error_message(error),
            )
        raise
    finally:
        connection.close()


def _stage_and_replace(connection: psycopg.Connection) -> int:
    """Load the CSV into a temporary table and replace Bronze after the count check."""
    column_definitions = ",\n                ".join(
        f"{column} TEXT NULL" for column in SOURCE_COLUMNS
    )
    with connection.cursor() as cursor:
        cursor.execute(
            f"""
            CREATE TEMP TABLE {STAGE_TABLE} (
                {column_definitions},
                source_file_name TEXT NOT NULL,
                source_row_number BIGINT NOT NULL
            ) ON COMMIT DROP
            """
        )

        with SOURCE_FILE.open(encoding="utf-8-sig", newline="") as file:
            reader = csv.DictReader(file)
            if reader.fieldnames != SOURCE_COLUMNS:
                raise ValueError(
                    f"{FILE_NAME} header mismatch.\n"
                    f"Expected: {SOURCE_COLUMNS}\n"
                    f"Actual:   {reader.fieldnames}"
                )

            batch: list[tuple] = []
            rows_read = 0
            statement = stage_insert_sql()

            for source_row_number, row in enumerate(reader, start=1):
                batch.append(
                    tuple(row[column] or None for column in SOURCE_COLUMNS)
                    + (FILE_NAME, source_row_number)
                )
                rows_read += 1
                if len(batch) == BATCH_SIZE:
                    cursor.executemany(statement, batch)
                    batch.clear()

            if batch:
                cursor.executemany(statement, batch)

        cursor.execute(f"SELECT COUNT(*) FROM {STAGE_TABLE}")
        staged_rows = cursor.fetchone()[0]
        if rows_read != EXPECTED_ROWS or staged_rows != EXPECTED_ROWS:
            raise RuntimeError(
                f"{FILE_NAME} stage reconciliation failed: "
                f"read {rows_read}, staged {staged_rows}, expected {EXPECTED_ROWS}"
            )

        columns = ", ".join(SOURCE_COLUMNS)
        cursor.execute(f"DELETE FROM {TARGET_TABLE}")
        cursor.execute(
            f"""
            INSERT INTO {TARGET_TABLE} (
                {columns},
                source_file_name,
                source_row_number
            )
            SELECT
                {columns},
                source_file_name,
                source_row_number
            FROM {STAGE_TABLE}
            ORDER BY source_row_number
            """
        )
        cursor.execute(f"SELECT COUNT(*) FROM {TARGET_TABLE}")
        rows_loaded = cursor.fetchone()[0]
        if rows_loaded != EXPECTED_ROWS:
            raise RuntimeError(
                f"{TARGET_TABLE} reconciliation failed: "
                f"read {rows_read}, loaded {rows_loaded}, expected {EXPECTED_ROWS}"
            )

    return rows_read


if __name__ == "__main__":
    main()
