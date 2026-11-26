"""Profile all nine Olist CSV source files and their relationships.

The profiler uses only Python's standard library and streams CSV records. It
does not modify source files or load data into PostgreSQL.
"""

from __future__ import annotations

import csv
from collections import Counter
from datetime import datetime
from decimal import Decimal, InvalidOperation
from pathlib import Path
from typing import Iterator


PROJECT_ROOT = Path(__file__).resolve().parents[1]
SOURCE_DIR = PROJECT_ROOT / "data" / "source" / "olist"

EXPECTED_COLUMNS = {
    "olist_customers_dataset.csv": [
        "customer_id",
        "customer_unique_id",
        "customer_zip_code_prefix",
        "customer_city",
        "customer_state",
    ],
    "olist_geolocation_dataset.csv": [
        "geolocation_zip_code_prefix",
        "geolocation_lat",
        "geolocation_lng",
        "geolocation_city",
        "geolocation_state",
    ],
    "olist_order_items_dataset.csv": [
        "order_id",
        "order_item_id",
        "product_id",
        "seller_id",
        "shipping_limit_date",
        "price",
        "freight_value",
    ],
    "olist_order_payments_dataset.csv": [
        "order_id",
        "payment_sequential",
        "payment_type",
        "payment_installments",
        "payment_value",
    ],
    "olist_order_reviews_dataset.csv": [
        "review_id",
        "order_id",
        "review_score",
        "review_comment_title",
        "review_comment_message",
        "review_creation_date",
        "review_answer_timestamp",
    ],
    "olist_orders_dataset.csv": [
        "order_id",
        "customer_id",
        "order_status",
        "order_purchase_timestamp",
        "order_approved_at",
        "order_delivered_carrier_date",
        "order_delivered_customer_date",
        "order_estimated_delivery_date",
    ],
    "olist_products_dataset.csv": [
        "product_id",
        "product_category_name",
        "product_name_lenght",
        "product_description_lenght",
        "product_photos_qty",
        "product_weight_g",
        "product_length_cm",
        "product_height_cm",
        "product_width_cm",
    ],
    "olist_sellers_dataset.csv": [
        "seller_id",
        "seller_zip_code_prefix",
        "seller_city",
        "seller_state",
    ],
    "product_category_name_translation.csv": [
        "product_category_name",
        "product_category_name_english",
    ],
}


def clean(value: str | None) -> str:
    """Normalize a source value only for profiling comparisons."""
    return (value or "").strip()


def iter_rows(file_name: str) -> Iterator[dict[str, str]]:
    """Yield CSV records after validating the exact source header."""
    path = SOURCE_DIR / file_name
    if not path.is_file():
        raise FileNotFoundError(f"Source file not found: {path}")

    with path.open(encoding="utf-8-sig", newline="") as file:
        reader = csv.DictReader(file)
        actual_columns = reader.fieldnames or []
        expected_columns = EXPECTED_COLUMNS[file_name]

        if actual_columns != expected_columns:
            raise ValueError(
                f"{file_name} header mismatch.\n"
                f"Expected: {expected_columns}\n"
                f"Actual:   {actual_columns}"
            )

        yield from reader


def profile_table(file_name: str) -> tuple[int, Counter[str]]:
    """Count records and blank values for every source column."""
    blank_counts: Counter[str] = Counter()
    row_count = 0

    for row in iter_rows(file_name):
        row_count += 1
        for column in EXPECTED_COLUMNS[file_name]:
            if not clean(row[column]):
                blank_counts[column] += 1

    return row_count, blank_counts


def profile_key(file_name: str, columns: tuple[str, ...]) -> dict[str, int | bool]:
    """Profile a single-column or composite candidate key."""
    key_counts: Counter[tuple[str, ...]] = Counter()

    for row in iter_rows(file_name):
        key = tuple(clean(row[column]) for column in columns)
        key_counts[key] += 1

    blank_rows = sum(
        count for key, count in key_counts.items() if any(not value for value in key)
    )
    duplicate_values = sum(1 for count in key_counts.values() if count > 1)
    duplicate_rows = sum(count - 1 for count in key_counts.values() if count > 1)

    return {
        "rows": sum(key_counts.values()),
        "distinct": len(key_counts),
        "blank_rows": blank_rows,
        "duplicate_values": duplicate_values,
        "duplicate_rows": duplicate_rows,
        "maximum_occurrences": max(key_counts.values(), default=0),
        "valid": blank_rows == 0 and duplicate_rows == 0,
    }


def load_values(file_name: str, column: str) -> set[str]:
    """Load the nonblank distinct values of one reference column."""
    return {
        value
        for row in iter_rows(file_name)
        if (value := clean(row[column]))
    }


def profile_relationship(
    child_file: str,
    child_column: str,
    parent_values: set[str],
) -> dict[str, int]:
    """Profile a single-column child-to-parent relationship."""
    child_counts: Counter[str] = Counter()
    blank_rows = 0
    orphan_rows = 0
    orphan_values: set[str] = set()

    for row in iter_rows(child_file):
        value = clean(row[child_column])
        if not value:
            blank_rows += 1
            continue

        child_counts[value] += 1
        if value not in parent_values:
            orphan_rows += 1
            orphan_values.add(value)

    matched_parent_values = set(child_counts) & parent_values

    return {
        "child_rows_with_value": sum(child_counts.values()),
        "distinct_child_values": len(child_counts),
        "blank_child_rows": blank_rows,
        "orphan_rows": orphan_rows,
        "distinct_orphan_values": len(orphan_values),
        "referenced_parent_values": len(matched_parent_values),
        "unreferenced_parent_values": len(parent_values - set(child_counts)),
        "maximum_child_rows_per_value": max(child_counts.values(), default=0),
    }


def profile_numeric(file_name: str, column: str) -> dict[str, Decimal | int | None]:
    """Profile parse failures, signs, and range for a numeric source column."""
    blank_count = 0
    invalid_count = 0
    negative_count = 0
    zero_count = 0
    minimum: Decimal | None = None
    maximum: Decimal | None = None

    for row in iter_rows(file_name):
        raw_value = clean(row[column])
        if not raw_value:
            blank_count += 1
            continue

        try:
            value = Decimal(raw_value)
        except InvalidOperation:
            invalid_count += 1
            continue

        negative_count += value < 0
        zero_count += value == 0
        minimum = value if minimum is None else min(minimum, value)
        maximum = value if maximum is None else max(maximum, value)

    return {
        "blanks": blank_count,
        "invalid": invalid_count,
        "negative": negative_count,
        "zero": zero_count,
        "minimum": minimum,
        "maximum": maximum,
    }


def profile_timestamp(file_name: str, column: str) -> dict[str, datetime | int | None]:
    """Profile ISO-like timestamp parsing and observed range."""
    blank_count = 0
    invalid_count = 0
    minimum: datetime | None = None
    maximum: datetime | None = None

    for row in iter_rows(file_name):
        raw_value = clean(row[column])
        if not raw_value:
            blank_count += 1
            continue

        try:
            value = datetime.fromisoformat(raw_value)
        except ValueError:
            invalid_count += 1
            continue

        minimum = value if minimum is None else min(minimum, value)
        maximum = value if maximum is None else max(maximum, value)

    return {
        "blanks": blank_count,
        "invalid": invalid_count,
        "minimum": minimum,
        "maximum": maximum,
    }


def value_counts(file_name: str, column: str) -> Counter[str]:
    """Count normalized values, retaining blanks as an explicit label."""
    return Counter(
        clean(row[column]) or "<blank>"
        for row in iter_rows(file_name)
    )


def profile_distinct_values_per_group(
    file_name: str,
    group_column: str,
    value_column: str,
) -> dict[str, int]:
    """Count distinct related values within each nonblank group."""
    grouped_values: dict[str, set[str]] = {}

    for row in iter_rows(file_name):
        group = clean(row[group_column])
        value = clean(row[value_column])
        if group and value:
            grouped_values.setdefault(group, set()).add(value)

    distinct_counts = [len(values) for values in grouped_values.values()]
    return {
        "groups": len(grouped_values),
        "groups_with_multiple_values": sum(
            1 for count in distinct_counts if count > 1
        ),
        "maximum_distinct_values": max(distinct_counts, default=0),
    }


def count_outside_numeric_range(
    file_name: str,
    column: str,
    minimum: Decimal,
    maximum: Decimal,
) -> int:
    """Count parseable nonblank numeric values outside an expected range."""
    outside_range = 0

    for row in iter_rows(file_name):
        raw_value = clean(row[column])
        if not raw_value:
            continue

        try:
            value = Decimal(raw_value)
        except InvalidOperation:
            continue

        outside_range += value < minimum or value > maximum

    return outside_range


def print_key(
    label: str,
    result: dict[str, int | bool],
    structural_failures: list[str],
) -> None:
    """Print a candidate-key result and record structural failures."""
    status = "PASS" if result["valid"] else "FAIL"
    print(f"\n[{status}] {label}")
    print(f"  Rows: {result['rows']:,}")
    print(f"  Distinct key combinations: {result['distinct']:,}")
    print(f"  Rows containing a blank key component: {result['blank_rows']:,}")
    print(f"  Duplicated key combinations: {result['duplicate_values']:,}")
    print(f"  Extra rows caused by duplicates: {result['duplicate_rows']:,}")
    print(f"  Maximum occurrences of one key: {result['maximum_occurrences']:,}")

    if not result["valid"]:
        structural_failures.append(label)


def print_relationship(
    label: str,
    result: dict[str, int],
    structural_failures: list[str],
    require_complete_match: bool = True,
) -> None:
    """Print foreign-key evidence and optionally enforce complete matching."""
    valid = (
        result["blank_child_rows"] == 0
        and result["orphan_rows"] == 0
    )
    status = "PASS" if valid else ("FAIL" if require_complete_match else "REVIEW")
    print(f"\n[{status}] {label}")
    print(f"  Child rows with a value: {result['child_rows_with_value']:,}")
    print(f"  Distinct child values: {result['distinct_child_values']:,}")
    print(f"  Blank child rows: {result['blank_child_rows']:,}")
    print(f"  Orphan child rows: {result['orphan_rows']:,}")
    print(f"  Distinct orphan values: {result['distinct_orphan_values']:,}")
    print(f"  Referenced parent values: {result['referenced_parent_values']:,}")
    print(f"  Unreferenced parent values: {result['unreferenced_parent_values']:,}")
    print(
        "  Maximum child rows for one relationship value: "
        f"{result['maximum_child_rows_per_value']:,}"
    )

    if require_complete_match and not valid:
        structural_failures.append(label)


def print_distribution(label: str, counts: Counter[str]) -> None:
    """Print a sorted categorical distribution."""
    print(f"\n{label}")
    for value, count in sorted(counts.items()):
        print(f"  {value}: {count:,}")


def main() -> int:
    """Run all source-file, key, relationship, and basic value checks."""
    structural_failures: list[str] = []

    print("Olist comprehensive source profiling")
    print(f"Source directory: {SOURCE_DIR}")

    print("\n=== 1. FILE, HEADER, ROW, AND BLANK PROFILES ===")
    table_profiles: dict[str, tuple[int, Counter[str]]] = {}
    for file_name in EXPECTED_COLUMNS:
        row_count, blank_counts = profile_table(file_name)
        table_profiles[file_name] = (row_count, blank_counts)
        print(f"\n{file_name}")
        print(f"  Rows: {row_count:,}")
        blank_columns = {
            column: blank_counts[column]
            for column in EXPECTED_COLUMNS[file_name]
            if blank_counts[column]
        }
        if not blank_columns:
            print("  Blank values: none")
        else:
            print("  Blank values:")
            for column, count in blank_columns.items():
                print(f"    {column}: {count:,}")

    print("\n=== 2. CANDIDATE KEY PROFILES ===")
    key_definitions = [
        ("orders.order_id", "olist_orders_dataset.csv", ("order_id",)),
        ("customers.customer_id", "olist_customers_dataset.csv", ("customer_id",)),
        (
            "order_items.(order_id, order_item_id)",
            "olist_order_items_dataset.csv",
            ("order_id", "order_item_id"),
        ),
        (
            "payments.(order_id, payment_sequential)",
            "olist_order_payments_dataset.csv",
            ("order_id", "payment_sequential"),
        ),
        (
            "reviews.(review_id, order_id)",
            "olist_order_reviews_dataset.csv",
            ("review_id", "order_id"),
        ),
        ("products.product_id", "olist_products_dataset.csv", ("product_id",)),
        ("sellers.seller_id", "olist_sellers_dataset.csv", ("seller_id",)),
        (
            "category_translation.product_category_name",
            "product_category_name_translation.csv",
            ("product_category_name",),
        ),
    ]
    for label, file_name, columns in key_definitions:
        print_key(
            label,
            profile_key(file_name, columns),
            structural_failures,
        )

    review_id_profile = profile_key(
        "olist_order_reviews_dataset.csv", ("review_id",)
    )
    review_order_profile = profile_key(
        "olist_order_reviews_dataset.csv", ("order_id",)
    )
    print("\n[OBSERVATION] Reviews are not one row per review_id or order_id")
    print(
        "  Duplicated review_id values: "
        f"{review_id_profile['duplicate_values']:,}"
    )
    print(
        "  Duplicated order_id values: "
        f"{review_order_profile['duplicate_values']:,}"
    )
    print(
        "  The observed unique row identifier is the composite "
        "(review_id, order_id)."
    )

    print("\n=== 3. FOREIGN KEY AND CARDINALITY PROFILES ===")
    order_ids = load_values("olist_orders_dataset.csv", "order_id")
    customer_ids = load_values("olist_customers_dataset.csv", "customer_id")
    product_ids = load_values("olist_products_dataset.csv", "product_id")
    seller_ids = load_values("olist_sellers_dataset.csv", "seller_id")
    translated_categories = load_values(
        "product_category_name_translation.csv", "product_category_name"
    )
    geolocation_prefixes = load_values(
        "olist_geolocation_dataset.csv", "geolocation_zip_code_prefix"
    )

    relationships = [
        (
            "orders.customer_id -> customers.customer_id",
            "olist_orders_dataset.csv",
            "customer_id",
            customer_ids,
            True,
        ),
        (
            "order_items.order_id -> orders.order_id",
            "olist_order_items_dataset.csv",
            "order_id",
            order_ids,
            True,
        ),
        (
            "order_items.product_id -> products.product_id",
            "olist_order_items_dataset.csv",
            "product_id",
            product_ids,
            True,
        ),
        (
            "order_items.seller_id -> sellers.seller_id",
            "olist_order_items_dataset.csv",
            "seller_id",
            seller_ids,
            True,
        ),
        (
            "payments.order_id -> orders.order_id",
            "olist_order_payments_dataset.csv",
            "order_id",
            order_ids,
            True,
        ),
        (
            "reviews.order_id -> orders.order_id",
            "olist_order_reviews_dataset.csv",
            "order_id",
            order_ids,
            True,
        ),
        (
            "products.product_category_name -> translation.product_category_name",
            "olist_products_dataset.csv",
            "product_category_name",
            translated_categories,
            False,
        ),
        (
            "customers.customer_zip_code_prefix -> geolocation prefix",
            "olist_customers_dataset.csv",
            "customer_zip_code_prefix",
            geolocation_prefixes,
            False,
        ),
        (
            "sellers.seller_zip_code_prefix -> geolocation prefix",
            "olist_sellers_dataset.csv",
            "seller_zip_code_prefix",
            geolocation_prefixes,
            False,
        ),
    ]
    relationship_results: dict[str, dict[str, int]] = {}
    for label, child_file, child_column, parent_values, required in relationships:
        result = profile_relationship(child_file, child_column, parent_values)
        relationship_results[label] = result
        print_relationship(label, result, structural_failures, required)

    print("\n=== 4. BUSINESS-GRAIN AND DISTRIBUTION PROFILES ===")
    customer_unique_counts = value_counts(
        "olist_customers_dataset.csv", "customer_unique_id"
    )
    repeat_customer_ids = sum(
        1
        for value, count in customer_unique_counts.items()
        if value != "<blank>" and count > 1
    )
    print("\nCustomer identity")
    print(
        "  Distinct customer_unique_id values: "
        f"{len(customer_unique_counts) - ('<blank>' in customer_unique_counts):,}"
    )
    print(
        "  customer_unique_id values appearing more than once: "
        f"{repeat_customer_ids:,}"
    )
    print(
        "  Maximum order-level customer rows for one customer_unique_id: "
        f"{max(customer_unique_counts.values(), default=0):,}"
    )

    item_order_counts = value_counts("olist_order_items_dataset.csv", "order_id")
    multi_item_orders = sum(
        1
        for value, count in item_order_counts.items()
        if value != "<blank>" and count > 1
    )
    print("\nOrder-item grain")
    print(f"  Distinct orders represented by items: {len(item_order_counts):,}")
    print(f"  Orders containing multiple item rows: {multi_item_orders:,}")
    print(
        "  Maximum item rows in one order: "
        f"{max(item_order_counts.values(), default=0):,}"
    )

    item_order_ids = {
        value for value in item_order_counts if value != "<blank>"
    }
    orders_without_items_by_status: Counter[str] = Counter()
    for row in iter_rows("olist_orders_dataset.csv"):
        if clean(row["order_id"]) not in item_order_ids:
            orders_without_items_by_status[
                clean(row["order_status"]) or "<blank>"
            ] += 1
    print_distribution(
        "Orders without item rows, by status",
        orders_without_items_by_status,
    )

    seller_per_order = profile_distinct_values_per_group(
        "olist_order_items_dataset.csv", "order_id", "seller_id"
    )
    print("\nSeller participation within orders")
    print(
        "  Orders represented in order items: "
        f"{seller_per_order['groups']:,}"
    )
    print(
        "  Orders fulfilled by multiple distinct sellers: "
        f"{seller_per_order['groups_with_multiple_values']:,}"
    )
    print(
        "  Maximum distinct sellers in one order: "
        f"{seller_per_order['maximum_distinct_values']:,}"
    )

    payment_order_counts = value_counts(
        "olist_order_payments_dataset.csv", "order_id"
    )
    review_order_counts = value_counts(
        "olist_order_reviews_dataset.csv", "order_id"
    )
    print("\nPayment and review multiplicity")
    print(
        "  Orders with multiple payment rows: "
        f"{sum(count > 1 for count in payment_order_counts.values()):,}"
    )
    print(
        "  Maximum payment rows for one order: "
        f"{max(payment_order_counts.values(), default=0):,}"
    )
    print(
        "  Orders with multiple review rows: "
        f"{sum(count > 1 for count in review_order_counts.values()):,}"
    )
    print(
        "  Maximum review rows for one order: "
        f"{max(review_order_counts.values(), default=0):,}"
    )

    geolocation_prefix_counts = value_counts(
        "olist_geolocation_dataset.csv", "geolocation_zip_code_prefix"
    )
    repeated_geo_prefixes = sum(
        1
        for value, count in geolocation_prefix_counts.items()
        if value != "<blank>" and count > 1
    )
    print("\nGeolocation grain")
    print(
        "  Distinct ZIP-code prefixes: "
        f"{len(geolocation_prefix_counts) - ('<blank>' in geolocation_prefix_counts):,}"
    )
    print(f"  ZIP-code prefixes with multiple rows: {repeated_geo_prefixes:,}")
    print(
        "  Maximum geolocation rows for one ZIP-code prefix: "
        f"{max(geolocation_prefix_counts.values(), default=0):,}"
    )

    print_distribution(
        "Order-status distribution",
        value_counts("olist_orders_dataset.csv", "order_status"),
    )
    print_distribution(
        "Payment-type distribution",
        value_counts("olist_order_payments_dataset.csv", "payment_type"),
    )
    print_distribution(
        "Review-score distribution",
        value_counts("olist_order_reviews_dataset.csv", "review_score"),
    )

    print("\n=== 5. NUMERIC AND TIMESTAMP PROFILES ===")
    numeric_fields = [
        ("olist_order_items_dataset.csv", "price"),
        ("olist_order_items_dataset.csv", "freight_value"),
        ("olist_order_payments_dataset.csv", "payment_installments"),
        ("olist_order_payments_dataset.csv", "payment_value"),
        ("olist_order_reviews_dataset.csv", "review_score"),
        ("olist_products_dataset.csv", "product_weight_g"),
        ("olist_products_dataset.csv", "product_length_cm"),
        ("olist_products_dataset.csv", "product_height_cm"),
        ("olist_products_dataset.csv", "product_width_cm"),
        ("olist_geolocation_dataset.csv", "geolocation_lat"),
        ("olist_geolocation_dataset.csv", "geolocation_lng"),
    ]
    numeric_profiles: dict[str, dict[str, Decimal | int | None]] = {}
    for file_name, column in numeric_fields:
        label = f"{file_name}.{column}"
        result = profile_numeric(file_name, column)
        numeric_profiles[label] = result
        print(f"\n{label}")
        print(f"  Blanks: {result['blanks']:,}")
        print(f"  Invalid numeric values: {result['invalid']:,}")
        print(f"  Negative values: {result['negative']:,}")
        print(f"  Zero values: {result['zero']:,}")
        print(f"  Minimum: {result['minimum']}")
        print(f"  Maximum: {result['maximum']}")

    timestamp_fields = [
        ("olist_orders_dataset.csv", "order_purchase_timestamp"),
        ("olist_orders_dataset.csv", "order_approved_at"),
        ("olist_orders_dataset.csv", "order_delivered_carrier_date"),
        ("olist_orders_dataset.csv", "order_delivered_customer_date"),
        ("olist_orders_dataset.csv", "order_estimated_delivery_date"),
        ("olist_order_items_dataset.csv", "shipping_limit_date"),
        ("olist_order_reviews_dataset.csv", "review_creation_date"),
        ("olist_order_reviews_dataset.csv", "review_answer_timestamp"),
    ]
    for file_name, column in timestamp_fields:
        result = profile_timestamp(file_name, column)
        print(f"\n{file_name}.{column}")
        print(f"  Blanks: {result['blanks']:,}")
        print(f"  Invalid timestamps: {result['invalid']:,}")
        print(f"  Minimum: {result['minimum']}")
        print(f"  Maximum: {result['maximum']}")

    review_scores = numeric_profiles[
        "olist_order_reviews_dataset.csv.review_score"
    ]
    payment_installments = numeric_profiles[
        "olist_order_payments_dataset.csv.payment_installments"
    ]
    latitude_outside_broad_brazil_bounds = count_outside_numeric_range(
        "olist_geolocation_dataset.csv",
        "geolocation_lat",
        Decimal("-35"),
        Decimal("6"),
    )
    longitude_outside_broad_brazil_bounds = count_outside_numeric_range(
        "olist_geolocation_dataset.csv",
        "geolocation_lng",
        Decimal("-74"),
        Decimal("-32"),
    )

    print("\n=== 6. DATA-QUALITY OBSERVATIONS ===")
    print(
        "  Products with blank category names: "
        f"{table_profiles['olist_products_dataset.csv'][1]['product_category_name']:,}"
    )
    category_relationship = relationship_results[
        "products.product_category_name -> translation.product_category_name"
    ]
    print(
        "  Product rows with unmatched nonblank category names: "
        f"{category_relationship['orphan_rows']:,}"
    )
    print(
        "  Payment rows with zero installments: "
        f"{payment_installments['zero']:,}"
    )
    print(
        "  Review score observed range: "
        f"{review_scores['minimum']} to {review_scores['maximum']}"
    )
    print(
        "  Latitude rows outside broad Brazil bounds (-35 to 6): "
        f"{latitude_outside_broad_brazil_bounds:,}"
    )
    print(
        "  Longitude rows outside broad Brazil bounds (-74 to -32): "
        f"{longitude_outside_broad_brazil_bounds:,}"
    )
    print(
        "  Geolocation ZIP prefixes are not unique; do not join raw geolocation "
        "directly to facts."
    )
    print(
        "  Reviews require a documented canonicalization rule because review_id "
        "and order_id individually repeat."
    )

    print("\n=== 7. OVERALL RESULT ===")
    if structural_failures:
        print("Structural result: FAIL")
        print("Failed checks:")
        for failure in structural_failures:
            print(f"  - {failure}")
        return 1

    print("Structural result: PASS")
    print(
        "Quality observations still require documented Silver-layer decisions; "
        "a structural PASS does not mean every value is clean."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
