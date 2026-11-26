"""Profile the first Olist source relationship: orders to customers.

This script uses only Python's standard library. It does not modify the source
CSV files and does not load data into PostgreSQL.
"""

from __future__ import annotations

import csv
from collections import Counter
from pathlib import Path


PROJECT_ROOT = Path(__file__).resolve().parents[1]
SOURCE_DIR = PROJECT_ROOT / "data" / "source" / "olist"
ORDERS_PATH = SOURCE_DIR / "olist_orders_dataset.csv"
CUSTOMERS_PATH = SOURCE_DIR / "olist_customers_dataset.csv"


def read_csv(path: Path, required_columns: set[str]) -> list[dict[str, str]]:
    """Read a CSV file after confirming that its required columns exist."""
    if not path.is_file():
        raise FileNotFoundError(f"Source file not found: {path}")

    with path.open(encoding="utf-8-sig", newline="") as file:
        reader = csv.DictReader(file)
        actual_columns = set(reader.fieldnames or [])
        missing_columns = required_columns - actual_columns

        if missing_columns:
            missing = ", ".join(sorted(missing_columns))
            raise ValueError(f"{path.name} is missing required columns: {missing}")

        return list(reader)


def profile_candidate_key(
    rows: list[dict[str, str]], column: str
) -> dict[str, int | bool]:
    """Return null and duplicate evidence for a candidate primary key."""
    values = [row[column].strip() for row in rows]
    non_null_values = [value for value in values if value]
    counts = Counter(non_null_values)

    null_count = len(values) - len(non_null_values)
    duplicate_values = sum(1 for count in counts.values() if count > 1)
    duplicate_rows = sum(count - 1 for count in counts.values() if count > 1)

    return {
        "rows": len(values),
        "distinct_non_null": len(counts),
        "nulls": null_count,
        "duplicate_values": duplicate_values,
        "duplicate_rows": duplicate_rows,
        "valid": null_count == 0 and duplicate_rows == 0,
    }


def print_candidate_key_result(
    table: str, column: str, result: dict[str, int | bool]
) -> None:
    """Print candidate-key evidence in a readable format."""
    status = "PASS" if result["valid"] else "FAIL"
    print(f"\n[{status}] Candidate key: {table}.{column}")
    print(f"  Rows: {result['rows']:,}")
    print(f"  Distinct non-null values: {result['distinct_non_null']:,}")
    print(f"  Null or blank values: {result['nulls']:,}")
    print(f"  Duplicated key values: {result['duplicate_values']:,}")
    print(f"  Extra rows caused by duplicates: {result['duplicate_rows']:,}")


def main() -> int:
    """Run the orders-and-customers profiling checks."""
    orders = read_csv(
        ORDERS_PATH,
        {"order_id", "customer_id", "order_status"},
    )
    customers = read_csv(
        CUSTOMERS_PATH,
        {"customer_id", "customer_unique_id"},
    )

    print("Olist source profiling: orders and customers")
    print(f"Orders rows: {len(orders):,}")
    print(f"Customers rows: {len(customers):,}")

    orders_key = profile_candidate_key(orders, "order_id")
    customers_key = profile_candidate_key(customers, "customer_id")
    print_candidate_key_result("orders", "order_id", orders_key)
    print_candidate_key_result("customers", "customer_id", customers_key)

    customer_ids = {
        row["customer_id"].strip()
        for row in customers
        if row["customer_id"].strip()
    }
    order_customer_ids = [
        row["customer_id"].strip()
        for row in orders
        if row["customer_id"].strip()
    ]
    orphan_customer_ids = [
        customer_id
        for customer_id in order_customer_ids
        if customer_id not in customer_ids
    ]
    blank_order_customer_ids = sum(
        1 for row in orders if not row["customer_id"].strip()
    )
    fk_valid = not orphan_customer_ids and blank_order_customer_ids == 0
    fk_status = "PASS" if fk_valid else "FAIL"

    print(
        "\n"
        f"[{fk_status}] Foreign key: "
        "orders.customer_id -> customers.customer_id"
    )
    print(f"  Blank foreign keys: {blank_order_customer_ids:,}")
    print(f"  Orphan foreign-key rows: {len(orphan_customer_ids):,}")
    print(f"  Distinct orphan values: {len(set(orphan_customer_ids)):,}")

    orders_per_customer_id = Counter(order_customer_ids)
    reused_customer_ids = sum(
        1 for count in orders_per_customer_id.values() if count > 1
    )
    max_orders_per_customer_id = max(orders_per_customer_id.values(), default=0)
    one_to_one_observed = reused_customer_ids == 0 and fk_valid
    relationship_status = "PASS" if one_to_one_observed else "REVIEW"

    print("\nObserved orders-to-customer_id cardinality")
    print(f"  Status: {relationship_status}")
    print(f"  customer_id values linked to multiple orders: {reused_customer_ids:,}")
    print(f"  Maximum orders for one customer_id: {max_orders_per_customer_id:,}")

    unique_customer_counts = Counter(
        row["customer_unique_id"].strip()
        for row in customers
        if row["customer_unique_id"].strip()
    )
    blank_unique_customer_ids = sum(
        1 for row in customers if not row["customer_unique_id"].strip()
    )
    repeat_customer_ids = sum(
        1 for count in unique_customer_counts.values() if count > 1
    )
    max_order_records_per_person = max(unique_customer_counts.values(), default=0)

    print("\nRepeat-customer evidence")
    print(f"  Distinct customer_unique_id values: {len(unique_customer_counts):,}")
    print(f"  Blank customer_unique_id values: {blank_unique_customer_ids:,}")
    print(
        "  customer_unique_id values appearing in multiple customer rows: "
        f"{repeat_customer_ids:,}"
    )
    print(
        "  Maximum order-level customer rows for one customer_unique_id: "
        f"{max_order_records_per_person:,}"
    )

    status_counts = Counter(
        row["order_status"].strip() or "<blank>" for row in orders
    )
    print("\nOrder-status distribution")
    for status, count in sorted(status_counts.items()):
        print(f"  {status}: {count:,}")

    structural_checks_passed = (
        bool(orders_key["valid"])
        and bool(customers_key["valid"])
        and fk_valid
    )
    print(
        "\nOverall structural result: "
        f"{'PASS' if structural_checks_passed else 'FAIL'}"
    )

    return 0 if structural_checks_passed else 1


if __name__ == "__main__":
    raise SystemExit(main())
