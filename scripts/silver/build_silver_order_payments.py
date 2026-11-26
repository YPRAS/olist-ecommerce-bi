"""Build silver.order_payments from the Bronze payments table."""

from pathlib import Path

from run_build import run_build


PROJECT_ROOT = Path(__file__).resolve().parents[2]


def main() -> None:
    """Replace silver.order_payments and stop when an acceptance check fails."""
    run_build(
        "silver.order_payments",
        [
            PROJECT_ROOT / "sql" / "silver" / "001_create_silver_schema.sql",
            PROJECT_ROOT / "sql" / "silver" / "008_build_order_payments.sql",
        ],
    )


if __name__ == "__main__":
    main()
