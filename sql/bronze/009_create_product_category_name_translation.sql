CREATE TABLE IF NOT EXISTS bronze.product_category_name_translation (
    product_category_name TEXT NULL,
    product_category_name_english TEXT NULL,
    source_file_name TEXT NOT NULL,
    source_row_number BIGINT NOT NULL,
    loaded_at_utc TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
