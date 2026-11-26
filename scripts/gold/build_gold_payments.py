"""Build the payment-side Gold tables.

The SQL files create the payment-type dimension, then the payment fact. The
shared date, customer, and status dimensions must already exist. This script
runs the payment files in one transaction and logs the payment totals after
the checks pass.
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
    """Replace the payment-side Gold tables and stop when a check fails."""
    configure_logging()
    run_build(
        "gold.fact_payments",
        [
            SQL_DIRECTORY / "001_create_gold_schema.sql",
            SQL_DIRECTORY / "011_drop_payment_mart.sql",
            SQL_DIRECTORY / "012_build_dim_payment_type.sql",
            SQL_DIRECTORY / "013_build_fact_payments.sql",
        ],
    )
    _log_summary()


def _log_summary() -> None:
    """Report the accepted payment counts without treating them as a second build."""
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
                    (SELECT COUNT(*) FROM gold.dim_payment_type),
                    (SELECT COUNT(*) FROM gold.fact_payments),
                    (SELECT COUNT(DISTINCT order_id) FROM gold.fact_payments),
                    (SELECT COALESCE(SUM(payment_value), 0) FROM gold.fact_payments),
                    (
                        SELECT COALESCE(SUM(payment_value), 0)
                        FROM gold.fact_payments
                        WHERE payment_type = 'credit_card'
                    ),
                    (
                        SELECT COALESCE(SUM(payment_value), 0)
                        FROM gold.fact_payments
                        WHERE payment_type = 'boleto'
                    ),
                    (
                        SELECT COALESCE(SUM(payment_value), 0)
                        FROM gold.fact_payments
                        WHERE payment_type = 'voucher'
                    ),
                    (
                        SELECT COALESCE(SUM(payment_value), 0)
                        FROM gold.fact_payments
                        WHERE payment_type = 'debit_card'
                    ),
                    (
                        SELECT COALESCE(SUM(payment_value), 0)
                        FROM gold.fact_payments
                        WHERE payment_type = 'not_defined'
                    )
                """
            )
            (
                type_rows,
                payment_rows,
                payment_orders,
                payment_value,
                credit_card_value,
                boleto_value,
                voucher_value,
                debit_card_value,
                not_defined_value,
            ) = cursor.fetchone()
        logger.info(
            "Payment mart accepted: dim_payment_type=%s fact_payments=%s "
            "orders_with_payments=%s payment_value=%s credit_card=%s "
            "boleto=%s voucher=%s debit_card=%s not_defined=%s",
            type_rows,
            payment_rows,
            payment_orders,
            payment_value,
            credit_card_value,
            boleto_value,
            voucher_value,
            debit_card_value,
            not_defined_value,
        )
    finally:
        connection.close()


if __name__ == "__main__":
    main()
