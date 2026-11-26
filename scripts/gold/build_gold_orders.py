"""Build the order-side Gold tables.

The SQL files create the date, status, and customer dimensions, then the
order fact. This script runs those files in one transaction and logs the
delivery and repeat counts after the checks pass.

The drop also removes the item and payment facts, because they reference
the shared dimensions. Rerun the item build and the payment build after
this script.
"""

import logging
import os
from pathlib import Path

import psycopg

from logging_setup import configure_logging
from run_build import run_build


logger = logging.getLogger(f"gold.{Path(__file__).stem}")

PROJECT_ROOT = Path(__file__).resolve().parents[2]
SQL_DIRECTORY = PROJECT_ROOT / "sql" / "gold"


def main() -> None:
    """Replace the order-side Gold tables and stop when a check fails."""
    configure_logging()
    run_build(
        "gold.fact_orders",
        [
            SQL_DIRECTORY / "001_create_gold_schema.sql",
            SQL_DIRECTORY / "002_drop_order_mart.sql",
            SQL_DIRECTORY / "003_build_dim_date.sql",
            SQL_DIRECTORY / "004_build_dim_order_status.sql",
            SQL_DIRECTORY / "005_build_dim_customer.sql",
            SQL_DIRECTORY / "006_build_fact_orders.sql",
        ],
    )
    _log_summary()


def _log_summary() -> None:
    """Report the accepted order-side counts without treating them as a second build."""
    connection = psycopg.connect(
        host=os.environ["PGHOST"],
        port=os.environ["PGPORT"],
        dbname=os.environ["PGDATABASE"],
        user=os.environ["PGUSER"],
        password=os.environ["PGPASSWORD"],
    )
    try:
        with connection.cursor() as cursor:
            cursor.execute(
                """
                SELECT
                    (SELECT COUNT(*) FROM gold.dim_date),
                    (SELECT MIN(full_date) FROM gold.dim_date),
                    (SELECT MAX(full_date) FROM gold.dim_date),
                    (SELECT COUNT(*) FROM gold.dim_order_status),
                    (SELECT COUNT(*) FROM gold.dim_customer),
                    (SELECT COUNT(*) FROM gold.fact_orders),
                    (SELECT COALESCE(SUM(is_delivery_eligible), 0) FROM gold.fact_orders),
                    (SELECT COALESCE(SUM(is_on_time), 0) FROM gold.fact_orders),
                    (SELECT COALESCE(SUM(is_late), 0) FROM gold.fact_orders),
                    (SELECT COALESCE(SUM(is_reviewed), 0) FROM gold.fact_orders),
                    (SELECT COALESCE(SUM(is_low_score), 0) FROM gold.fact_orders),
                    (SELECT COALESCE(SUM(is_subsequent_delivered_order), 0) FROM gold.fact_orders),
                    (
                        SELECT COUNT(DISTINCT customer_unique_id)
                        FROM gold.dim_customer
                        WHERE is_lifetime_repeat_purchaser
                    )
                """
            )
            (
                date_rows,
                first_date,
                last_date,
                status_rows,
                customer_rows,
                order_rows,
                eligible_orders,
                on_time_orders,
                late_orders,
                reviewed_orders,
                low_score_orders,
                subsequent_orders,
                repeat_people,
            ) = cursor.fetchone()
        logger.info(
            "Order mart accepted: dim_date=%s first_date=%s last_date=%s "
            "dim_order_status=%s dim_customer=%s fact_orders=%s "
            "delivery_eligible=%s on_time=%s late=%s reviewed=%s "
            "low_score=%s subsequent_delivered_orders=%s "
            "lifetime_repeat_people=%s",
            date_rows,
            first_date,
            last_date,
            status_rows,
            customer_rows,
            order_rows,
            eligible_orders,
            on_time_orders,
            late_orders,
            reviewed_orders,
            low_score_orders,
            subsequent_orders,
            repeat_people,
        )
    finally:
        connection.close()


if __name__ == "__main__":
    main()
