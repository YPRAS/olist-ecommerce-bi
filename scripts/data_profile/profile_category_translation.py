"""Profile category translation uniqueness and product-category coverage."""

from profile_all_sources import (
    load_values,
    print_key,
    print_relationship,
    profile_key,
    profile_relationship,
)
from profile_script_helpers import finish_profile, print_table_summary


FILE_NAME = "product_category_name_translation.csv"


def main() -> int:
    """Run translation-key and product-category coverage checks."""
    failures: list[str] = []
    print("Olist category-translation profiling")
    print_table_summary(FILE_NAME)

    print_key(
        "category_translation.product_category_name",
        profile_key(FILE_NAME, ("product_category_name",)),
        failures,
    )

    translated_categories = load_values(FILE_NAME, "product_category_name")
    print_relationship(
        "products.product_category_name -> translation.product_category_name",
        profile_relationship(
            "olist_products_dataset.csv",
            "product_category_name",
            translated_categories,
        ),
        failures,
        require_complete_match=False,
    )

    return finish_profile(failures)


if __name__ == "__main__":
    raise SystemExit(main())
