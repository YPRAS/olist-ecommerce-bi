"""Build silver.products from the Bronze products table."""

from pathlib import Path

from run_build import run_build


PROJECT_ROOT = Path(__file__).resolve().parents[2]


def main() -> None:
    """Replace silver.products and stop when one of its acceptance checks fails."""
    run_build(
        "silver.products",
        [
            PROJECT_ROOT / "sql" / "silver" / "001_create_silver_schema.sql",
            PROJECT_ROOT / "sql" / "silver" / "006_build_products.sql",
        ],
    )


if __name__ == "__main__":
    main()
