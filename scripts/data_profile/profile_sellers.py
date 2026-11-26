"""Profile Olist sellers and their geolocation-prefix coverage."""

from profile_all_sources import (
    load_values,
    print_key,
    print_relationship,
    profile_key,
    profile_relationship,
)
from profile_script_helpers import finish_profile, print_table_summary


FILE_NAME = "olist_sellers_dataset.csv"


def main() -> int:
    """Run seller-key and geography-reference checks."""
    failures: list[str] = []
    print("Olist sellers profiling")
    print_table_summary(FILE_NAME)

    print_key(
        "sellers.seller_id",
        profile_key(FILE_NAME, ("seller_id",)),
        failures,
    )

    geolocation_prefixes = load_values(
        "olist_geolocation_dataset.csv", "geolocation_zip_code_prefix"
    )
    print_relationship(
        "sellers.seller_zip_code_prefix -> geolocation prefix",
        profile_relationship(
            FILE_NAME, "seller_zip_code_prefix", geolocation_prefixes
        ),
        failures,
        require_complete_match=False,
    )

    return finish_profile(failures)


if __name__ == "__main__":
    raise SystemExit(main())
