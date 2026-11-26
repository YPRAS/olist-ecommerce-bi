CREATE TABLE IF NOT EXISTS bronze.olist_order_items (
    order_id TEXT NULL,
    order_item_id TEXT NULL,
    product_id TEXT NULL,
    seller_id TEXT NULL,
    shipping_limit_date TEXT NULL,
    price TEXT NULL,
    freight_value TEXT NULL,
    source_file_name TEXT NOT NULL,
    source_row_number BIGINT NOT NULL,
    loaded_at_utc TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
