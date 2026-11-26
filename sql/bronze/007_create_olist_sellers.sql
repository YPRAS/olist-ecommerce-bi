CREATE TABLE IF NOT EXISTS bronze.olist_sellers (
    seller_id TEXT NULL,
    seller_zip_code_prefix TEXT NULL,
    seller_city TEXT NULL,
    seller_state TEXT NULL,
    source_file_name TEXT NOT NULL,
    source_row_number BIGINT NOT NULL,
    loaded_at_utc TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
