"""Profile Olist products, category coverage, and physical attributes."""

from profile_all_sources import (
    load_values,
    print_key,
    print_relationship,
    profile_key,
    profile_relationship,
)
from profile_script_helpers import (
    finish_profile,
    print_numeric_fields,
    print_table_summary,
)


FILE_NAME = "olist_products_dataset.csv"


def main() -> int:
    """Run product-key, category, and numeric-attribute checks."""
    failures: list[str] = []
    print("Olist products profiling")
    print_table_summary(FILE_NAME)

    print_key(
        "products.product_id",
        profile_key(FILE_NAME, ("product_id",)),
        failures,
    )

    categories = load_values(
        "product_category_name_translation.csv", "product_category_name"
    )
    print_relationship(
        "products.product_category_name -> translation.product_category_name",
        profile_relationship(FILE_NAME, "product_category_name", categories),
        failures,
        require_complete_match=False,
    )

    print_numeric_fields(
        FILE_NAME,
        [
            "product_name_lenght",
            "product_description_lenght",
            "product_photos_qty",
            "product_weight_g",
            "product_length_cm",
            "product_height_cm",
            "product_width_cm",
        ],
    )

    return finish_profile(failures)


if __name__ == "__main__":
    raise SystemExit(main())
