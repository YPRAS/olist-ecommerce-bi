"""Build silver.orders from the Bronze orders table.

The SQL file creates and checks the table. This script connects, runs that
file, and logs the known out-of-order timestamp counts. Those counts do not
stop the build.
"""

import logging
import os
import time
from pathlib import Path

import psycopg

from execute_sql import execute_sql_file
from logging_setup import configure_logging


logger = logging.getLogger(f"silver.{Path(__file__).stem}")


PROJECT_ROOT = Path(__file__).resolve().parents[2]
SCHEMA_SQL = PROJECT_ROOT / "sql" / "silver" / "001_create_silver_schema.sql"
ORDERS_SQL = PROJECT_ROOT / "sql" / "silver" / "002_build_orders.sql"


def main() -> None:
    """Replace silver.orders and stop when one of its acceptance checks fails."""
    configure_logging()
    started = time.perf_counter()
    logger.info("Build started: table=silver.orders")
    connection = psycopg.connect(
        host=os.environ["PGHOST"],
        port=os.environ["PGPORT"],
        dbname=os.environ["PGDATABASE"],
        user=os.environ["PGUSER"],
        password=os.environ["PGPASSWORD"],
    )
    try:
        with connection.transaction():
            execute_sql_file(connection, SCHEMA_SQL)
            execute_sql_file(connection, ORDERS_SQL)
        _log_sequence_counts(connection)
        logger.info(
            "Build finished: table=silver.orders duration_seconds=%.2f",
            time.perf_counter() - started,
        )
    except Exception:
        logger.exception("Build failed: table=silver.orders")
        raise
    finally:
        connection.close()


def _log_sequence_counts(connection: psycopg.Connection) -> None:
    """Report out-of-order timestamps without treating them as a build failure."""
    with connection.cursor() as cursor:
        cursor.execute(
            """
            SELECT
                COUNT(*) FILTER (
                    WHERE order_delivered_carrier_date < order_approved_at
                ),
                COUNT(*) FILTER (
                    WHERE order_delivered_carrier_date < order_purchase_timestamp
                ),
                COUNT(*) FILTER (
                    WHERE order_delivered_customer_date < order_approved_at
                ),
                COUNT(*) FILTER (
                    WHERE order_delivered_customer_date
                        < order_delivered_carrier_date
                )
            FROM silver.orders
            """
        )
        carrier_before_approval, carrier_before_purchase, customer_before_approval, customer_before_carrier = cursor.fetchone()
    logger.info(
        "Timestamp sequence retained: carrier_before_approval=%s "
        "carrier_before_purchase=%s customer_before_approval=%s "
        "customer_before_carrier=%s",
        carrier_before_approval,
        carrier_before_purchase,
        customer_before_approval,
        customer_before_carrier,
    )


if __name__ == "__main__":
    main()
