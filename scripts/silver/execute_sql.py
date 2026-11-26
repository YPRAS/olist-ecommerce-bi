"""Execute a Silver SQL file inside the caller's transaction."""

from pathlib import Path

import psycopg


def execute_sql_file(connection: psycopg.Connection, sql_path: Path) -> None:
    """Run every statement in a SQL file.

    ClientCursor uses PostgreSQL's simple query protocol, which accepts the
    multiple statements stored in one SQL file. The caller owns the transaction.
    """
    script = sql_path.read_text(encoding="utf-8")
    with psycopg.ClientCursor(connection) as cursor:
        cursor.execute(script)
