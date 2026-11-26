"""Profile Olist order reviews, duplicate identifiers, and score values."""

from profile_all_sources import (
    load_values,
    print_distribution,
    print_key,
    print_relationship,
    profile_key,
    profile_relationship,
    value_counts,
)
from profile_script_helpers import (
    finish_profile,
    print_numeric_fields,
    print_table_summary,
    print_timestamp_fields,
)


FILE_NAME = "olist_order_reviews_dataset.csv"


def main() -> int:
    """Run review-grain, relationship, score, and timestamp checks."""
    failures: list[str] = []
    print("Olist order-reviews profiling")
    print_table_summary(FILE_NAME)

    print_key(
        "reviews.(review_id, order_id)",
        profile_key(FILE_NAME, ("review_id", "order_id")),
        failures,
    )

    review_id_result = profile_key(FILE_NAME, ("review_id",))
    review_order_result = profile_key(FILE_NAME, ("order_id",))
    print("\nIndividual identifier duplication")
    print(
        "  Duplicated review_id values: "
        f"{review_id_result['duplicate_values']:,}"
    )
    print(
        "  Duplicated order_id values: "
        f"{review_order_result['duplicate_values']:,}"
    )

    order_ids = load_values("olist_orders_dataset.csv", "order_id")
    print_relationship(
        "reviews.order_id -> orders.order_id",
        profile_relationship(FILE_NAME, "order_id", order_ids),
        failures,
    )

    review_counts = value_counts(FILE_NAME, "order_id")
    print("\nReview multiplicity")
    print(
        "  Orders with multiple review rows: "
        f"{sum(count > 1 for count in review_counts.values()):,}"
    )
    print(
        "  Maximum review rows in one order: "
        f"{max(review_counts.values(), default=0):,}"
    )
    print_distribution(
        "Review-score distribution",
        value_counts(FILE_NAME, "review_score"),
    )
    print_numeric_fields(FILE_NAME, ["review_score"])
    print_timestamp_fields(
        FILE_NAME,
        ["review_creation_date", "review_answer_timestamp"],
    )

    return finish_profile(failures)


if __name__ == "__main__":
    raise SystemExit(main())
