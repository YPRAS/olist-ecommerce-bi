CREATE TABLE IF NOT EXISTS bronze.olist_products (
    product_id TEXT NULL,
    product_category_name TEXT NULL,
    product_name_lenght TEXT NULL,
    product_description_lenght TEXT NULL,
    product_photos_qty TEXT NULL,
    product_weight_g TEXT NULL,
    product_length_cm TEXT NULL,
    product_height_cm TEXT NULL,
    product_width_cm TEXT NULL,
    source_file_name TEXT NOT NULL,
    source_row_number BIGINT NOT NULL,
    loaded_at_utc TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
