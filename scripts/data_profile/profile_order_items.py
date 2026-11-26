"""Profile Olist order items, composite grain, and parent relationships."""

from profile_all_sources import (
    load_values,
    print_key,
    print_relationship,
    profile_distinct_values_per_group,
    profile_key,
    profile_relationship,
    value_counts,
)
from profile_script_helpers import (
    finish_profile,
    print_numeric_fields,
    print_table_summary,
    print_timestamp_fields,
)


FILE_NAME = "olist_order_items_dataset.csv"


def main() -> int:
    """Run item-grain, relationship, and value checks."""
    failures: list[str] = []
    print("Olist order-items profiling")
    print_table_summary(FILE_NAME)

    print_key(
        "order_items.(order_id, order_item_id)",
        profile_key(FILE_NAME, ("order_id", "order_item_id")),
        failures,
    )

    relationships = [
        (
            "order_items.order_id -> orders.order_id",
            "order_id",
            load_values("olist_orders_dataset.csv", "order_id"),
        ),
        (
            "order_items.product_id -> products.product_id",
            "product_id",
            load_values("olist_products_dataset.csv", "product_id"),
        ),
        (
            "order_items.seller_id -> sellers.seller_id",
            "seller_id",
            load_values("olist_sellers_dataset.csv", "seller_id"),
        ),
    ]
    for label, column, parent_values in relationships:
        print_relationship(
            label,
            profile_relationship(FILE_NAME, column, parent_values),
            failures,
        )

    item_counts = value_counts(FILE_NAME, "order_id")
    multi_item_orders = sum(count > 1 for count in item_counts.values())
    seller_counts = profile_distinct_values_per_group(
        FILE_NAME, "order_id", "seller_id"
    )
    print("\nItem and seller grain")
    print(f"  Orders represented: {len(item_counts):,}")
    print(f"  Orders with multiple item rows: {multi_item_orders:,}")
    print(f"  Maximum item rows in one order: {max(item_counts.values()):,}")
    print(
        "  Orders with multiple sellers: "
        f"{seller_counts['groups_with_multiple_values']:,}"
    )
    print(
        "  Maximum sellers in one order: "
        f"{seller_counts['maximum_distinct_values']:,}"
    )

    print_numeric_fields(FILE_NAME, ["price", "freight_value"])
    print_timestamp_fields(FILE_NAME, ["shipping_limit_date"])
    return finish_profile(failures)


if __name__ == "__main__":
    raise SystemExit(main())
