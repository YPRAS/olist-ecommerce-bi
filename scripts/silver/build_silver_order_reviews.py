"""Build silver.order_reviews from the Bronze reviews table."""

from pathlib import Path

from run_build import run_build


PROJECT_ROOT = Path(__file__).resolve().parents[2]


def main() -> None:
    """Replace silver.order_reviews and stop when an acceptance check fails."""
    run_build(
        "silver.order_reviews",
        [
            PROJECT_ROOT / "sql" / "silver" / "001_create_silver_schema.sql",
            PROJECT_ROOT / "sql" / "silver" / "009_build_order_reviews.sql",
        ],
    )


if __name__ == "__main__":
    main()
