CREATE TABLE IF NOT EXISTS bronze.olist_order_payments (
    order_id TEXT NULL,
    payment_sequential TEXT NULL,
    payment_type TEXT NULL,
    payment_installments TEXT NULL,
    payment_value TEXT NULL,
    source_file_name TEXT NOT NULL,
    source_row_number BIGINT NOT NULL,
    loaded_at_utc TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
