"""Profile Olist geolocation grain, coordinates, and ZIP-prefix duplication."""

from decimal import Decimal

from profile_all_sources import (
    count_outside_numeric_range,
    value_counts,
)
from profile_script_helpers import (
    finish_profile,
    print_numeric_fields,
    print_table_summary,
)


FILE_NAME = "olist_geolocation_dataset.csv"


def main() -> int:
    """Run geolocation-grain and coordinate plausibility checks."""
    failures: list[str] = []
    print("Olist geolocation profiling")
    print_table_summary(FILE_NAME)

    prefix_counts = value_counts(FILE_NAME, "geolocation_zip_code_prefix")
    repeated_prefixes = sum(
        count > 1
        for value, count in prefix_counts.items()
        if value != "<blank>"
    )
    print("\nZIP-code-prefix grain")
    print(
        "  Distinct nonblank prefixes: "
        f"{len(prefix_counts) - ('<blank>' in prefix_counts):,}"
    )
    print(f"  Prefixes with multiple rows: {repeated_prefixes:,}")
    print(
        "  Maximum rows for one prefix: "
        f"{max(prefix_counts.values(), default=0):,}"
    )
    print("  Candidate primary key: none at raw source grain")

    print_numeric_fields(FILE_NAME, ["geolocation_lat", "geolocation_lng"])
    latitude_outside_bounds = count_outside_numeric_range(
        FILE_NAME, "geolocation_lat", Decimal("-35"), Decimal("6")
    )
    longitude_outside_bounds = count_outside_numeric_range(
        FILE_NAME, "geolocation_lng", Decimal("-74"), Decimal("-32")
    )
    print("\nBroad Brazil coordinate plausibility")
    print(f"  Latitude rows outside -35 to 6: {latitude_outside_bounds:,}")
    print(f"  Longitude rows outside -74 to -32: {longitude_outside_bounds:,}")
    print("  Raw ZIP prefixes are not safe dimension keys without consolidation.")

    return finish_profile(failures)


if __name__ == "__main__":
    raise SystemExit(main())
