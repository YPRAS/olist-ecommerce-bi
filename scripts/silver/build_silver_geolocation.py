"""Build the Silver geolocation observation and prefix tables."""

from pathlib import Path

from run_build import run_build


PROJECT_ROOT = Path(__file__).resolve().parents[2]


def main() -> None:
    """Replace both geolocation tables and stop when an acceptance check fails."""
    run_build(
        "silver.geolocation",
        [
            PROJECT_ROOT / "sql" / "silver" / "001_create_silver_schema.sql",
            PROJECT_ROOT / "sql" / "silver" / "010_build_geolocation.sql",
        ],
    )


if __name__ == "__main__":
    main()
