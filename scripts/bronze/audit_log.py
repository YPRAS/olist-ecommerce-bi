"""Write one PostgreSQL audit record for each Bronze load run."""

import os

import psycopg


def start_run(
    connection: psycopg.Connection,
    source_file_name: str,
    target_table: str,
) -> int:
    """Insert a started audit row and commit it before the data load begins."""
    with connection.transaction():
        with connection.cursor() as cursor:
            cursor.execute(
                """
                INSERT INTO audit.bronze_load_run (
                    source_file_name,
                    target_table,
                    started_at_utc,
                    status
                )
                VALUES (%s, %s, CURRENT_TIMESTAMP, 'started')
                RETURNING run_id
                """,
                (source_file_name, target_table),
            )
            run_id = cursor.fetchone()[0]
    return run_id


def finish_run(
    connection: psycopg.Connection,
    run_id: int,
    status: str,
    rows_read: int | None,
    rows_loaded: int | None,
    error_message: str | None,
) -> None:
    """Complete the audit row in its own committed transaction."""
    with connection.transaction():
        with connection.cursor() as cursor:
            cursor.execute(
                """
                UPDATE audit.bronze_load_run
                SET
                    finished_at_utc = CURRENT_TIMESTAMP,
                    status = %s,
                    rows_read = %s,
                    rows_loaded = %s,
                    error_message = %s
                WHERE run_id = %s
                """,
                (status, rows_read, rows_loaded, error_message, run_id),
            )


def safe_error_message(error: Exception) -> str:
    """Return an error message without the database password."""
    message = str(error)
    password = os.environ.get("PGPASSWORD")
    if password:
        message = message.replace(password, "***")
    return message[:2000]
