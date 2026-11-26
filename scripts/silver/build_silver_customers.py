"""Build silver.customers from the Bronze customers table."""

from pathlib import Path

from run_build import run_build


PROJECT_ROOT = Path(__file__).resolve().parents[2]


def main() -> None:
    """Replace silver.customers and stop when one of its acceptance checks fails."""
    run_build(
        "silver.customers",
        [
            PROJECT_ROOT / "sql" / "silver" / "001_create_silver_schema.sql",
            PROJECT_ROOT / "sql" / "silver" / "003_build_customers.sql",
        ],
    )


if __name__ == "__main__":
    main()
