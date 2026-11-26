CREATE TABLE IF NOT EXISTS bronze.olist_orders (
    order_id TEXT NULL,
    customer_id TEXT NULL,
    order_status TEXT NULL,
    order_purchase_timestamp TEXT NULL,
    order_approved_at TEXT NULL,
    order_delivered_carrier_date TEXT NULL,
    order_delivered_customer_date TEXT NULL,
    order_estimated_delivery_date TEXT NULL,
    source_file_name TEXT NOT NULL,
    source_row_number BIGINT NOT NULL,
    loaded_at_utc TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
