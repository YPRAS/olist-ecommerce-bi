"""Profile the Olist customers source and its customer/geography semantics."""

from collections import Counter

from profile_all_sources import (
    load_values,
    print_key,
    print_relationship,
    profile_key,
    profile_relationship,
    value_counts,
)
from profile_script_helpers import finish_profile, print_table_summary


FILE_NAME = "olist_customers_dataset.csv"


def main() -> int:
    """Run customer-specific structural and business-grain checks."""
    failures: list[str] = []
    print("Olist customers profiling")
    print_table_summary(FILE_NAME)

    print_key(
        "customers.customer_id",
        profile_key(FILE_NAME, ("customer_id",)),
        failures,
    )

    unique_customer_counts: Counter[str] = value_counts(
        FILE_NAME, "customer_unique_id"
    )
    repeat_identifiers = sum(
        count > 1
        for value, count in unique_customer_counts.items()
        if value != "<blank>"
    )
    print("\nCross-order customer identity")
    print(
        "  Distinct customer_unique_id values: "
        f"{len(unique_customer_counts) - ('<blank>' in unique_customer_counts):,}"
    )
    print(f"  Identifiers appearing more than once: {repeat_identifiers:,}")
    print(
        "  Maximum customer rows for one customer_unique_id: "
        f"{max(unique_customer_counts.values(), default=0):,}"
    )

    geolocation_prefixes = load_values(
        "olist_geolocation_dataset.csv", "geolocation_zip_code_prefix"
    )
    print_relationship(
        "customers.customer_zip_code_prefix -> geolocation prefix",
        profile_relationship(
            FILE_NAME, "customer_zip_code_prefix", geolocation_prefixes
        ),
        failures,
        require_complete_match=False,
    )

    return finish_profile(failures)


if __name__ == "__main__":
    raise SystemExit(main())
