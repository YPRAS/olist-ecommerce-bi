"""Build silver.order_items from the Bronze order-items table."""

from pathlib import Path

from run_build import run_build


PROJECT_ROOT = Path(__file__).resolve().parents[2]


def main() -> None:
    """Replace silver.order_items and stop when one of its acceptance checks fails."""
    run_build(
        "silver.order_items",
        [
            PROJECT_ROOT / "sql" / "silver" / "001_create_silver_schema.sql",
            PROJECT_ROOT / "sql" / "silver" / "007_build_order_items.sql",
        ],
    )


if __name__ == "__main__":
    main()
