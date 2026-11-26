CREATE TABLE IF NOT EXISTS bronze.olist_geolocation (
    geolocation_zip_code_prefix TEXT NULL,
    geolocation_lat TEXT NULL,
    geolocation_lng TEXT NULL,
    geolocation_city TEXT NULL,
    geolocation_state TEXT NULL,
    source_file_name TEXT NOT NULL,
    source_row_number BIGINT NOT NULL,
    loaded_at_utc TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
