"""Presentation helpers shared by the independently runnable profilers."""

from __future__ import annotations

from profile_all_sources import (
    EXPECTED_COLUMNS,
    profile_numeric,
    profile_table,
    profile_timestamp,
)


def print_table_summary(file_name: str) -> None:
    """Print row and blank counts after exact-header validation."""
    row_count, blank_counts = profile_table(file_name)
    print(f"\nFile: {file_name}")
    print(f"Rows: {row_count:,}")
    print("Blank values:")

    found_blank = False
    for column in EXPECTED_COLUMNS[file_name]:
        if blank_counts[column]:
            found_blank = True
            print(f"  {column}: {blank_counts[column]:,}")

    if not found_blank:
        print("  none")


def print_numeric_fields(file_name: str, columns: list[str]) -> None:
    """Print basic numeric validity and range evidence."""
    for column in columns:
        result = profile_numeric(file_name, column)
        print(f"\nNumeric field: {column}")
        print(f"  Blanks: {result['blanks']:,}")
        print(f"  Invalid: {result['invalid']:,}")
        print(f"  Negative: {result['negative']:,}")
        print(f"  Zero: {result['zero']:,}")
        print(f"  Minimum: {result['minimum']}")
        print(f"  Maximum: {result['maximum']}")


def print_timestamp_fields(file_name: str, columns: list[str]) -> None:
    """Print timestamp validity and observed ranges."""
    for column in columns:
        result = profile_timestamp(file_name, column)
        print(f"\nTimestamp field: {column}")
        print(f"  Blanks: {result['blanks']:,}")
        print(f"  Invalid: {result['invalid']:,}")
        print(f"  Minimum: {result['minimum']}")
        print(f"  Maximum: {result['maximum']}")


def finish_profile(structural_failures: list[str]) -> int:
    """Print and return a conventional process result."""
    print("\nOverall structural result:")
    if structural_failures:
        print("FAIL")
        for failure in structural_failures:
            print(f"  - {failure}")
        return 1

    print("PASS")
    print("Review observations may still require cleaning rules.")
    return 0
