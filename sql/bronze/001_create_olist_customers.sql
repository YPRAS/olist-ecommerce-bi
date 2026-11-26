CREATE TABLE IF NOT EXISTS bronze.olist_customers (
    customer_id TEXT NULL,
    customer_unique_id TEXT NULL,
    customer_zip_code_prefix TEXT NULL,
    customer_city TEXT NULL,
    customer_state TEXT NULL,
    source_file_name TEXT NOT NULL,
    source_row_number BIGINT NOT NULL,
    loaded_at_utc TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);