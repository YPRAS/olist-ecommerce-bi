-- Build silver.sellers from bronze.olist_sellers.
-- Bronze is only read. A failed check rolls this whole script back.

DROP TABLE IF EXISTS silver.sellers;

CREATE TABLE silver.sellers (
    seller_id TEXT NOT NULL,
    seller_zip_code_prefix TEXT NOT NULL,
    seller_city TEXT NOT NULL,
    seller_state TEXT NOT NULL,
    source_file_name TEXT NOT NULL,
    source_row_number BIGINT NOT NULL,
    transformed_at_utc TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT sellers_pkey PRIMARY KEY (seller_id),
    CONSTRAINT sellers_source_row_key UNIQUE (source_row_number),
    CONSTRAINT sellers_zip_prefix_length CHECK (
        char_length(seller_zip_code_prefix) = 5
    ),
    CONSTRAINT sellers_state_known CHECK (
        seller_state IN (
            'AC', 'AL', 'AM', 'AP', 'BA', 'CE', 'DF', 'ES', 'GO', 'MA',
            'MG', 'MS', 'MT', 'PA', 'PB', 'PE', 'PI', 'PR', 'RJ', 'RN',
            'RO', 'RR', 'RS', 'SC', 'SE', 'SP', 'TO'
        )
    )
);

INSERT INTO silver.sellers (
    seller_id,
    seller_zip_code_prefix,
    seller_city,
    seller_state,
    source_file_name,
    source_row_number
)
SELECT
    NULLIF(btrim(seller_id), ''),
    NULLIF(btrim(seller_zip_code_prefix), ''),
    NULLIF(btrim(seller_city), ''),
    NULLIF(btrim(seller_state), ''),
    NULLIF(btrim(source_file_name), ''),
    source_row_number
FROM bronze.olist_sellers;

DO $sellers_checks$
DECLARE
    row_count BIGINT;
    distinct_sellers BIGINT;
    min_row BIGINT;
    max_row BIGINT;
    distinct_rows BIGINT;
    items_without_seller BIGINT;
    missing_prefix_mismatch BIGINT;
BEGIN
    SELECT COUNT(*), COUNT(DISTINCT seller_id)
    INTO row_count, distinct_sellers
    FROM silver.sellers;

    IF row_count <> 3095 OR distinct_sellers <> 3095 THEN
        RAISE EXCEPTION
            'seller key check failed: rows %, distinct seller_id %',
            row_count,
            distinct_sellers;
    END IF;

    SELECT MIN(source_row_number), MAX(source_row_number), COUNT(DISTINCT source_row_number)
    INTO min_row, max_row, distinct_rows
    FROM silver.sellers;

    IF min_row <> 1 OR max_row <> 3095 OR distinct_rows <> 3095 THEN
        RAISE EXCEPTION
            'seller source_row_number check failed: min %, max %, distinct %',
            min_row, max_row, distinct_rows;
    END IF;

    SELECT COUNT(*)
    INTO items_without_seller
    FROM bronze.olist_order_items AS items
    LEFT JOIN silver.sellers AS sellers
        ON sellers.seller_id = NULLIF(btrim(items.seller_id), '')
    WHERE sellers.seller_id IS NULL;

    IF items_without_seller <> 0 THEN
        RAISE EXCEPTION 'order items without a seller: %', items_without_seller;
    END IF;

    WITH geolocation_prefixes AS (
        SELECT DISTINCT btrim(geolocation_zip_code_prefix) AS zip_prefix
        FROM bronze.olist_geolocation
    ),
    missing_prefixes AS (
        SELECT DISTINCT sellers.seller_zip_code_prefix AS zip_prefix
        FROM silver.sellers AS sellers
        LEFT JOIN geolocation_prefixes
            ON geolocation_prefixes.zip_prefix = sellers.seller_zip_code_prefix
        WHERE geolocation_prefixes.zip_prefix IS NULL
    )
    SELECT COUNT(*)
    INTO missing_prefix_mismatch
    FROM missing_prefixes AS actual
    FULL OUTER JOIN (
        VALUES
            ('02285'),
            ('07412'),
            ('37708'),
            ('71551'),
            ('72580'),
            ('82040'),
            ('91901')
    ) AS expected(zip_prefix)
        ON expected.zip_prefix = actual.zip_prefix
    WHERE expected.zip_prefix IS NULL
        OR actual.zip_prefix IS NULL;

    IF missing_prefix_mismatch <> 0 THEN
        RAISE EXCEPTION 'seller ZIP prefixes absent from geolocation changed';
    END IF;
END
$sellers_checks$;
