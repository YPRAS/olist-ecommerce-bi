CREATE TABLE IF NOT EXISTS bronze.olist_order_reviews (
    review_id TEXT NULL,
    order_id TEXT NULL,
    review_score TEXT NULL,
    review_comment_title TEXT NULL,
    review_comment_message TEXT NULL,
    review_creation_date TEXT NULL,
    review_answer_timestamp TEXT NULL,
    source_file_name TEXT NOT NULL,
    source_row_number BIGINT NOT NULL,
    loaded_at_utc TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
