"""Build the Silver category-translation table from Bronze."""

from pathlib import Path

from run_build import run_build


PROJECT_ROOT = Path(__file__).resolve().parents[2]


def main() -> None:
    """Replace the translation table and stop when an acceptance check fails."""
    run_build(
        "silver.product_category_name_translation",
        [
            PROJECT_ROOT / "sql" / "silver" / "001_create_silver_schema.sql",
            PROJECT_ROOT / "sql" / "silver" / "005_build_category_translation.sql",
        ],
    )


if __name__ == "__main__":
    main()
