"""Build silver.sellers from the Bronze sellers table."""

from pathlib import Path

from run_build import run_build


PROJECT_ROOT = Path(__file__).resolve().parents[2]


def main() -> None:
    """Replace silver.sellers and stop when one of its acceptance checks fails."""
    run_build(
        "silver.sellers",
        [
            PROJECT_ROOT / "sql" / "silver" / "001_create_silver_schema.sql",
            PROJECT_ROOT / "sql" / "silver" / "004_build_sellers.sql",
        ],
    )


if __name__ == "__main__":
    main()
