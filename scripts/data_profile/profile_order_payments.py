"""Profile Olist order payments and their order relationship."""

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
    print_numeric_fields,
    print_table_summary,
)


FILE_NAME = "olist_order_payments_dataset.csv"


def main() -> int:
    """Run payment-grain, relationship, and value checks."""
    failures: list[str] = []
    print("Olist order-payments profiling")
    print_table_summary(FILE_NAME)

    print_key(
        "payments.(order_id, payment_sequential)",
        profile_key(FILE_NAME, ("order_id", "payment_sequential")),
        failures,
    )

    order_ids = load_values("olist_orders_dataset.csv", "order_id")
    print_relationship(
        "payments.order_id -> orders.order_id",
        profile_relationship(FILE_NAME, "order_id", order_ids),
        failures,
    )

    payment_counts = value_counts(FILE_NAME, "order_id")
    print("\nPayment multiplicity")
    print(
        "  Orders with multiple payment rows: "
        f"{sum(count > 1 for count in payment_counts.values()):,}"
    )
    print(
        "  Maximum payment rows in one order: "
        f"{max(payment_counts.values(), default=0):,}"
    )
    print_distribution(
        "Payment-type distribution",
        value_counts(FILE_NAME, "payment_type"),
    )
    print_numeric_fields(
        FILE_NAME,
        ["payment_sequential", "payment_installments", "payment_value"],
    )

    return finish_profile(failures)


if __name__ == "__main__":
    raise SystemExit(main())
