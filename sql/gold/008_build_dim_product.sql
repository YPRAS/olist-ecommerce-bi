-- Build gold.dim_product from Silver products and the category translation.
-- Blank and untranslated categories become the English label Unknown.
-- Silver is only read. A failed check rolls this whole build back.

CREATE TABLE gold.dim_product (
    product_id TEXT NOT NULL,
    product_category_name TEXT NULL,
    product_category_name_english TEXT NOT NULL,
    category_mapping_status TEXT NOT NULL,
    source_row_number BIGINT NOT NULL,
    transformed_at_utc TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT dim_product_pkey PRIMARY KEY (product_id),
    CONSTRAINT dim_product_source_row_key UNIQUE (source_row_number),
    CONSTRAINT dim_product_english_present CHECK (
        char_length(btrim(product_category_name_english)) > 0
    ),
    CONSTRAINT dim_product_mapping_status_known CHECK (
        category_mapping_status IN ('translated', 'untranslated', 'missing')
    ),
    CONSTRAINT dim_product_mapping_matches_label CHECK (
        (
            category_mapping_status = 'translated'
            AND product_category_name IS NOT NULL
            AND product_category_name_english <> 'Unknown'
        )
        OR (
            category_mapping_status = 'untranslated'
            AND product_category_name IS NOT NULL
            AND product_category_name_english = 'Unknown'
        )
        OR (
            category_mapping_status = 'missing'
            AND product_category_name IS NULL
            AND product_category_name_english = 'Unknown'
        )
    )
);

COMMENT ON TABLE gold.dim_product IS
    'One row per product. The English category is Unknown when the Portuguese category is blank or has no translation.';

COMMENT ON COLUMN gold.dim_product.product_id IS
    'Primary key. Includes products that never appear on an order item.';
COMMENT ON COLUMN gold.dim_product.product_category_name IS
    'Portuguese category copied from Silver. Null when the source category is blank.';
COMMENT ON COLUMN gold.dim_product.product_category_name_english IS
    'English category used in reports. Unknown when category_mapping_status is untranslated or missing.';
COMMENT ON COLUMN gold.dim_product.category_mapping_status IS
    'translated, untranslated, or missing. This keeps a blank category distinct from a category that has no English name.';
COMMENT ON COLUMN gold.dim_product.source_row_number IS
    'Source row number copied from silver.products so the Gold row can be traced.';
COMMENT ON COLUMN gold.dim_product.transformed_at_utc IS
    'Time when this Gold row was built.';

INSERT INTO gold.dim_product (
    product_id,
    product_category_name,
    product_category_name_english,
    category_mapping_status,
    source_row_number
)
SELECT
    products.product_id,
    products.product_category_name,
    CASE
        WHEN translations.product_category_name IS NOT NULL
            THEN translations.product_category_name_english
        ELSE 'Unknown'
    END,
    CASE
        WHEN products.product_category_name IS NULL THEN 'missing'
        WHEN translations.product_category_name IS NULL THEN 'untranslated'
        ELSE 'translated'
    END,
    products.source_row_number
FROM silver.products AS products
LEFT JOIN silver.product_category_name_translation AS translations
    ON translations.product_category_name = products.product_category_name;

DO $dim_product_checks$
DECLARE
    row_count BIGINT;
    distinct_products BIGINT;
    translated_rows BIGINT;
    untranslated_rows BIGINT;
    missing_rows BIGINT;
    attribute_mismatch BIGINT;
    translation_mismatch BIGINT;
    missing_item_products BIGINT;
BEGIN
    SELECT
        COUNT(*),
        COUNT(DISTINCT product_id),
        COUNT(*) FILTER (WHERE category_mapping_status = 'translated'),
        COUNT(*) FILTER (WHERE category_mapping_status = 'untranslated'),
        COUNT(*) FILTER (WHERE category_mapping_status = 'missing')
    INTO
        row_count,
        distinct_products,
        translated_rows,
        untranslated_rows,
        missing_rows
    FROM gold.dim_product;

    IF row_count <> 32951
        OR distinct_products <> 32951
        OR translated_rows <> 32328
        OR untranslated_rows <> 13
        OR missing_rows <> 610 THEN
        RAISE EXCEPTION
            'dim_product count check failed: rows %, products %, translated %, untranslated %, missing %',
            row_count,
            distinct_products,
            translated_rows,
            untranslated_rows,
            missing_rows;
    END IF;

    SELECT COUNT(*)
    INTO attribute_mismatch
    FROM gold.dim_product AS gold_products
    JOIN silver.products AS silver_products
        ON silver_products.product_id = gold_products.product_id
    WHERE gold_products.product_category_name
            IS DISTINCT FROM silver_products.product_category_name
        OR gold_products.source_row_number
            IS DISTINCT FROM silver_products.source_row_number;

    IF attribute_mismatch <> 0 THEN
        RAISE EXCEPTION
            'dim_product attributes do not match Silver: %',
            attribute_mismatch;
    END IF;

    SELECT COUNT(*)
    INTO translation_mismatch
    FROM gold.dim_product AS products
    LEFT JOIN silver.product_category_name_translation AS translations
        ON translations.product_category_name = products.product_category_name
    WHERE (
            products.category_mapping_status = 'translated'
            AND products.product_category_name_english
                IS DISTINCT FROM translations.product_category_name_english
        )
        OR (
            products.category_mapping_status <> 'translated'
            AND products.product_category_name_english <> 'Unknown'
        )
        OR (
            products.category_mapping_status = 'missing'
            AND products.product_category_name IS NOT NULL
        )
        OR (
            products.category_mapping_status = 'untranslated'
            AND (
                products.product_category_name IS NULL
                OR translations.product_category_name IS NOT NULL
            )
        );

    IF translation_mismatch <> 0 THEN
        RAISE EXCEPTION
            'dim_product category labels do not match the translation rule: %',
            translation_mismatch;
    END IF;

    SELECT COUNT(*)
    INTO missing_item_products
    FROM silver.order_items AS items
    LEFT JOIN gold.dim_product AS products
        ON products.product_id = items.product_id
    WHERE products.product_id IS NULL;

    IF missing_item_products <> 0 THEN
        RAISE EXCEPTION
            'order items without a Gold product: %',
            missing_item_products;
    END IF;
END
$dim_product_checks$;
