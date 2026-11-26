"""Build the item-side Gold tables.

The SQL files create the product and seller dimensions, then the order-item
fact. The shared date, customer, and status dimensions must already exist.
This script runs the item files in one transaction and logs the merchandise
totals after the checks pass.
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
    """Replace the item-side Gold tables and stop when a check fails."""
    configure_logging()
    run_build(
        "gold.fact_order_items",
        [
            SQL_DIRECTORY / "001_create_gold_schema.sql",
            SQL_DIRECTORY / "007_drop_item_mart.sql",
            SQL_DIRECTORY / "008_build_dim_product.sql",
            SQL_DIRECTORY / "009_build_dim_seller.sql",
            SQL_DIRECTORY / "010_build_fact_order_items.sql",
        ],
    )
    _log_summary()


def _log_summary() -> None:
    """Report the accepted item-side counts without treating them as a second build."""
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
                    (SELECT COUNT(*) FROM gold.dim_product),
                    (
                        SELECT COUNT(*)
                        FROM gold.dim_product
                        WHERE category_mapping_status = 'missing'
                    ),
                    (
                        SELECT COUNT(*)
                        FROM gold.dim_product
                        WHERE category_mapping_status = 'untranslated'
                    ),
                    (SELECT COUNT(*) FROM gold.dim_seller),
                    (
                        SELECT COUNT(*)
                        FROM gold.dim_seller
                        WHERE approximate_latitude IS NULL
                    ),
                    (SELECT COUNT(*) FROM gold.fact_order_items),
                    (SELECT COUNT(DISTINCT order_id) FROM gold.fact_order_items),
                    (
                        SELECT COALESCE(SUM(price), 0)
                        FROM gold.fact_order_items
                        WHERE order_status = 'delivered'
                    ),
                    (
                        SELECT COALESCE(SUM(freight_value), 0)
                        FROM gold.fact_order_items
                        WHERE order_status = 'delivered'
                    ),
                    (
                        SELECT COALESCE(SUM(unit_count), 0)
                        FROM gold.fact_order_items
                        WHERE order_status = 'delivered'
                    )
                """
            )
            (
                product_rows,
                missing_categories,
                untranslated_categories,
                seller_rows,
                sellers_without_coordinates,
                item_rows,
                item_orders,
                delivered_price,
                delivered_freight,
                delivered_units,
            ) = cursor.fetchone()
        logger.info(
            "Item mart accepted: dim_product=%s missing_category=%s "
            "untranslated_category=%s dim_seller=%s "
            "sellers_without_coordinates=%s fact_order_items=%s "
            "orders_with_items=%s delivered_merchandise_value=%s "
            "delivered_freight_value=%s delivered_units=%s",
            product_rows,
            missing_categories,
            untranslated_categories,
            seller_rows,
            sellers_without_coordinates,
            item_rows,
            item_orders,
            delivered_price,
            delivered_freight,
            delivered_units,
        )
    finally:
        connection.close()


if __name__ == "__main__":
    main()
