-- Build gold.dim_seller from Silver sellers and the ZIP prefix table.
-- Seller city and state stay on the seller row. Coordinates are approximate.
-- Silver is only read. A failed check rolls this whole build back.

CREATE TABLE gold.dim_seller (
    seller_id TEXT NOT NULL,
    seller_zip_code_prefix TEXT NOT NULL,
    seller_city TEXT NOT NULL,
    seller_state TEXT NOT NULL,
    approximate_latitude NUMERIC NULL,
    approximate_longitude NUMERIC NULL,
    coordinate_status TEXT NULL,
    source_row_number BIGINT NOT NULL,
    transformed_at_utc TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT dim_seller_pkey PRIMARY KEY (seller_id),
    CONSTRAINT dim_seller_source_row_key UNIQUE (source_row_number),
    CONSTRAINT dim_seller_zip_prefix_length CHECK (
        char_length(seller_zip_code_prefix) = 5
    ),
    CONSTRAINT dim_seller_coordinate_status_known CHECK (
        coordinate_status IS NULL
        OR coordinate_status IN (
            'within_screening_bounds',
            'outside_screening_bounds'
        )
    ),
    CONSTRAINT dim_seller_coordinates_together CHECK (
        (
            approximate_latitude IS NULL
            AND approximate_longitude IS NULL
            AND coordinate_status IS NULL
        )
        OR (
            approximate_latitude IS NOT NULL
            AND approximate_longitude IS NOT NULL
            AND coordinate_status IS NOT NULL
        )
    )
);

COMMENT ON TABLE gold.dim_seller IS
    'One row per seller. City and state come from the seller record. Coordinates are approximate prefix means. There is no seller rating.';

COMMENT ON COLUMN gold.dim_seller.seller_id IS
    'Primary key.';
COMMENT ON COLUMN gold.dim_seller.seller_zip_code_prefix IS
    'Five-character ZIP prefix copied from Silver sellers.';
COMMENT ON COLUMN gold.dim_seller.seller_city IS
    'Seller city copied from Silver. This is the city used in reports.';
COMMENT ON COLUMN gold.dim_seller.seller_state IS
    'Seller state copied from Silver. Seller geography uses this column, not the geolocation state.';
COMMENT ON COLUMN gold.dim_seller.approximate_latitude IS
    'Approximate latitude from silver.geolocation_prefix. Null when the ZIP prefix has no prefix row. Not a precise address.';
COMMENT ON COLUMN gold.dim_seller.approximate_longitude IS
    'Approximate longitude from silver.geolocation_prefix. Null when the ZIP prefix has no prefix row. Not a precise address.';
COMMENT ON COLUMN gold.dim_seller.coordinate_status IS
    'within_screening_bounds or outside_screening_bounds from the prefix table. Null when the prefix is absent.';
COMMENT ON COLUMN gold.dim_seller.source_row_number IS
    'Source row number copied from silver.sellers so the Gold row can be traced.';
COMMENT ON COLUMN gold.dim_seller.transformed_at_utc IS
    'Time when this Gold row was built.';

INSERT INTO gold.dim_seller (
    seller_id,
    seller_zip_code_prefix,
    seller_city,
    seller_state,
    approximate_latitude,
    approximate_longitude,
    coordinate_status,
    source_row_number
)
SELECT
    sellers.seller_id,
    sellers.seller_zip_code_prefix,
    sellers.seller_city,
    sellers.seller_state,
    prefixes.geolocation_lat,
    prefixes.geolocation_lng,
    prefixes.coordinate_status,
    sellers.source_row_number
FROM silver.sellers AS sellers
LEFT JOIN silver.geolocation_prefix AS prefixes
    ON prefixes.geolocation_zip_code_prefix = sellers.seller_zip_code_prefix;

DO $dim_seller_checks$
DECLARE
    row_count BIGINT;
    distinct_sellers BIGINT;
    attribute_mismatch BIGINT;
    coordinate_mismatch BIGINT;
    missing_coordinates BIGINT;
    missing_item_sellers BIGINT;
BEGIN
    SELECT COUNT(*), COUNT(DISTINCT seller_id)
    INTO row_count, distinct_sellers
    FROM gold.dim_seller;

    IF row_count <> 3095 OR distinct_sellers <> 3095 THEN
        RAISE EXCEPTION
            'dim_seller key check failed: rows %, seller_id %',
            row_count,
            distinct_sellers;
    END IF;

    SELECT COUNT(*)
    INTO attribute_mismatch
    FROM gold.dim_seller AS gold_sellers
    JOIN silver.sellers AS silver_sellers
        ON silver_sellers.seller_id = gold_sellers.seller_id
    WHERE gold_sellers.seller_zip_code_prefix
            IS DISTINCT FROM silver_sellers.seller_zip_code_prefix
        OR gold_sellers.seller_city IS DISTINCT FROM silver_sellers.seller_city
        OR gold_sellers.seller_state IS DISTINCT FROM silver_sellers.seller_state
        OR gold_sellers.source_row_number
            IS DISTINCT FROM silver_sellers.source_row_number;

    IF attribute_mismatch <> 0 THEN
        RAISE EXCEPTION
            'dim_seller attributes do not match Silver: %',
            attribute_mismatch;
    END IF;

    SELECT COUNT(*)
    INTO coordinate_mismatch
    FROM gold.dim_seller AS sellers
    LEFT JOIN silver.geolocation_prefix AS prefixes
        ON prefixes.geolocation_zip_code_prefix = sellers.seller_zip_code_prefix
    WHERE sellers.approximate_latitude IS DISTINCT FROM prefixes.geolocation_lat
        OR sellers.approximate_longitude IS DISTINCT FROM prefixes.geolocation_lng
        OR sellers.coordinate_status IS DISTINCT FROM prefixes.coordinate_status;

    IF coordinate_mismatch <> 0 THEN
        RAISE EXCEPTION
            'dim_seller coordinates do not match the prefix table: %',
            coordinate_mismatch;
    END IF;

    SELECT COUNT(*)
    INTO missing_coordinates
    FROM gold.dim_seller
    WHERE approximate_latitude IS NULL;

    IF missing_coordinates <> 7 THEN
        RAISE EXCEPTION
            'dim_seller missing-coordinate check failed: %',
            missing_coordinates;
    END IF;

    SELECT COUNT(*)
    INTO missing_item_sellers
    FROM silver.order_items AS items
    LEFT JOIN gold.dim_seller AS sellers
        ON sellers.seller_id = items.seller_id
    WHERE sellers.seller_id IS NULL;

    IF missing_item_sellers <> 0 THEN
        RAISE EXCEPTION
            'order items without a Gold seller: %',
            missing_item_sellers;
    END IF;
END
$dim_seller_checks$;
