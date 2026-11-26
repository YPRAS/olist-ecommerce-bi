-- Build silver.products from bronze.olist_products.
-- Bronze keeps the source spelling lenght. Silver uses length.
-- A failed check rolls this whole script back.

DROP TABLE IF EXISTS silver.products;

CREATE TABLE silver.products (
    product_id TEXT NOT NULL,
    product_category_name TEXT NULL,
    product_name_length INTEGER NULL,
    product_description_length INTEGER NULL,
    product_photos_qty INTEGER NULL,
    product_weight_g INTEGER NULL,
    product_length_cm INTEGER NULL,
    product_height_cm INTEGER NULL,
    product_width_cm INTEGER NULL,
    source_file_name TEXT NOT NULL,
    source_row_number BIGINT NOT NULL,
    transformed_at_utc TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT products_pkey PRIMARY KEY (product_id),
    CONSTRAINT products_source_row_key UNIQUE (source_row_number),
    CONSTRAINT products_measures_nonnegative CHECK (
        (product_name_length IS NULL OR product_name_length >= 0)
        AND (product_description_length IS NULL OR product_description_length >= 0)
        AND (product_photos_qty IS NULL OR product_photos_qty >= 0)
        AND (product_weight_g IS NULL OR product_weight_g >= 0)
        AND (product_length_cm IS NULL OR product_length_cm >= 0)
        AND (product_height_cm IS NULL OR product_height_cm >= 0)
        AND (product_width_cm IS NULL OR product_width_cm >= 0)
    )
);

INSERT INTO silver.products (
    product_id,
    product_category_name,
    product_name_length,
    product_description_length,
    product_photos_qty,
    product_weight_g,
    product_length_cm,
    product_height_cm,
    product_width_cm,
    source_file_name,
    source_row_number
)
SELECT
    NULLIF(btrim(product_id), ''),
    NULLIF(btrim(product_category_name), ''),
    NULLIF(btrim(product_name_lenght), '')::INTEGER,
    NULLIF(btrim(product_description_lenght), '')::INTEGER,
    NULLIF(btrim(product_photos_qty), '')::INTEGER,
    NULLIF(btrim(product_weight_g), '')::INTEGER,
    NULLIF(btrim(product_length_cm), '')::INTEGER,
    NULLIF(btrim(product_height_cm), '')::INTEGER,
    NULLIF(btrim(product_width_cm), '')::INTEGER,
    NULLIF(btrim(source_file_name), ''),
    source_row_number
FROM bronze.olist_products;

DO $products_checks$
DECLARE
    row_count BIGINT;
    distinct_products BIGINT;
    min_row BIGINT;
    max_row BIGINT;
    distinct_rows BIGINT;
    category_nulls BIGINT;
    name_nulls BIGINT;
    description_nulls BIGINT;
    photo_nulls BIGINT;
    weight_nulls BIGINT;
    length_nulls BIGINT;
    height_nulls BIGINT;
    width_nulls BIGINT;
    zero_weights BIGINT;
    negative_measures BIGINT;
    pc_gamer_rows BIGINT;
    kitchen_rows BIGINT;
    items_without_product BIGINT;
BEGIN
    SELECT COUNT(*), COUNT(DISTINCT product_id)
    INTO row_count, distinct_products
    FROM silver.products;

    IF row_count <> 32951 OR distinct_products <> 32951 THEN
        RAISE EXCEPTION
            'product key check failed: rows %, distinct product_id %',
            row_count,
            distinct_products;
    END IF;

    SELECT
        COUNT(*) FILTER (WHERE product_category_name IS NULL),
        COUNT(*) FILTER (WHERE product_name_length IS NULL),
        COUNT(*) FILTER (WHERE product_description_length IS NULL),
        COUNT(*) FILTER (WHERE product_photos_qty IS NULL),
        COUNT(*) FILTER (WHERE product_weight_g IS NULL),
        COUNT(*) FILTER (WHERE product_length_cm IS NULL),
        COUNT(*) FILTER (WHERE product_height_cm IS NULL),
        COUNT(*) FILTER (WHERE product_width_cm IS NULL),
        COUNT(*) FILTER (WHERE product_weight_g = 0)
    INTO
        category_nulls,
        name_nulls,
        description_nulls,
        photo_nulls,
        weight_nulls,
        length_nulls,
        height_nulls,
        width_nulls,
        zero_weights
    FROM silver.products;

    IF category_nulls <> 610
        OR name_nulls <> 610
        OR description_nulls <> 610
        OR photo_nulls <> 610
        OR weight_nulls <> 2
        OR length_nulls <> 2
        OR height_nulls <> 2
        OR width_nulls <> 2
        OR zero_weights <> 4 THEN
        RAISE EXCEPTION
            'product null or zero-weight counts changed';
    END IF;

    SELECT COUNT(*)
    INTO negative_measures
    FROM silver.products
    WHERE product_name_length < 0
        OR product_description_length < 0
        OR product_photos_qty < 0
        OR product_weight_g < 0
        OR product_length_cm < 0
        OR product_height_cm < 0
        OR product_width_cm < 0;

    IF negative_measures <> 0 THEN
        RAISE EXCEPTION 'product measures contain negatives: %', negative_measures;
    END IF;

    SELECT
        COUNT(*) FILTER (WHERE product_category_name = 'pc_gamer'),
        COUNT(*) FILTER (
            WHERE product_category_name
                = 'portateis_cozinha_e_preparadores_de_alimentos'
        )
    INTO pc_gamer_rows, kitchen_rows
    FROM silver.products;

    IF pc_gamer_rows <> 3 OR kitchen_rows <> 10 THEN
        RAISE EXCEPTION
            'untranslated category counts changed: pc_gamer %, kitchen %',
            pc_gamer_rows,
            kitchen_rows;
    END IF;

    SELECT MIN(source_row_number), MAX(source_row_number), COUNT(DISTINCT source_row_number)
    INTO min_row, max_row, distinct_rows
    FROM silver.products;

    IF min_row <> 1 OR max_row <> 32951 OR distinct_rows <> 32951 THEN
        RAISE EXCEPTION
            'product source_row_number check failed: min %, max %, distinct %',
            min_row, max_row, distinct_rows;
    END IF;

    SELECT COUNT(*)
    INTO items_without_product
    FROM bronze.olist_order_items AS items
    LEFT JOIN silver.products AS products
        ON products.product_id = NULLIF(btrim(items.product_id), '')
    WHERE products.product_id IS NULL;

    IF items_without_product <> 0 THEN
        RAISE EXCEPTION 'order items without a product: %', items_without_product;
    END IF;
END
$products_checks$;
