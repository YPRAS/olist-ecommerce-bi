"""Profile the Olist orders source, lifecycle fields, and customer relationship."""

from profile_all_sources import (
    load_values,
    print_distribution,
    print_key,
    print_relationship,
    profile_key,
    profile_relationship,
    value_counts,
)
from profile_script_helpers import (
    finish_profile,
    print_table_summary,
    print_timestamp_fields,
)


FILE_NAME = "olist_orders_dataset.csv"


def main() -> int:
    """Run order-specific structural and lifecycle checks."""
    failures: list[str] = []
    print("Olist orders profiling")
    print_table_summary(FILE_NAME)

    print_key(
        "orders.order_id",
        profile_key(FILE_NAME, ("order_id",)),
        failures,
    )

    customer_ids = load_values("olist_customers_dataset.csv", "customer_id")
    print_relationship(
        "orders.customer_id -> customers.customer_id",
        profile_relationship(FILE_NAME, "customer_id", customer_ids),
        failures,
    )

    print_distribution(
        "Order-status distribution",
        value_counts(FILE_NAME, "order_status"),
    )
    print_timestamp_fields(
        FILE_NAME,
        [
            "order_purchase_timestamp",
            "order_approved_at",
            "order_delivered_carrier_date",
            "order_delivered_customer_date",
            "order_estimated_delivery_date",
        ],
    )

    return finish_profile(failures)


if __name__ == "__main__":
    raise SystemExit(main())
