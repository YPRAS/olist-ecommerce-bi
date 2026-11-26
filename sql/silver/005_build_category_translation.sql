-- Build silver.product_category_name_translation from Bronze.
-- Bronze is only read. A failed check rolls this whole script back.

DROP TABLE IF EXISTS silver.product_category_name_translation;

CREATE TABLE silver.product_category_name_translation (
    product_category_name TEXT NOT NULL,
    product_category_name_english TEXT NOT NULL,
    source_file_name TEXT NOT NULL,
    source_row_number BIGINT NOT NULL,
    transformed_at_utc TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT category_translation_pkey PRIMARY KEY (product_category_name),
    CONSTRAINT category_translation_english_key UNIQUE (product_category_name_english),
    CONSTRAINT category_translation_source_row_key UNIQUE (source_row_number)
);

INSERT INTO silver.product_category_name_translation (
    product_category_name,
    product_category_name_english,
    source_file_name,
    source_row_number
)
SELECT
    NULLIF(btrim(product_category_name), ''),
    NULLIF(btrim(product_category_name_english), ''),
    NULLIF(btrim(source_file_name), ''),
    source_row_number
FROM bronze.product_category_name_translation;

DO $category_translation_checks$
DECLARE
    row_count BIGINT;
    distinct_portuguese BIGINT;
    distinct_english BIGINT;
    min_row BIGINT;
    max_row BIGINT;
    distinct_rows BIGINT;
    invented_names BIGINT;
BEGIN
    SELECT
        COUNT(*),
        COUNT(DISTINCT product_category_name),
        COUNT(DISTINCT product_category_name_english)
    INTO row_count, distinct_portuguese, distinct_english
    FROM silver.product_category_name_translation;

    IF row_count <> 71
        OR distinct_portuguese <> 71
        OR distinct_english <> 71 THEN
        RAISE EXCEPTION
            'category translation key check failed: rows %, portuguese %, english %',
            row_count,
            distinct_portuguese,
            distinct_english;
    END IF;

    SELECT MIN(source_row_number), MAX(source_row_number), COUNT(DISTINCT source_row_number)
    INTO min_row, max_row, distinct_rows
    FROM silver.product_category_name_translation;

    IF min_row <> 1 OR max_row <> 71 OR distinct_rows <> 71 THEN
        RAISE EXCEPTION
            'category source_row_number check failed: min %, max %, distinct %',
            min_row, max_row, distinct_rows;
    END IF;

    SELECT COUNT(*)
    INTO invented_names
    FROM silver.product_category_name_translation
    WHERE product_category_name IN (
        'pc_gamer',
        'portateis_cozinha_e_preparadores_de_alimentos'
    );

    IF invented_names <> 0 THEN
        RAISE EXCEPTION
            'translation table contains a product category that has no source translation';
    END IF;
END
$category_translation_checks$;
