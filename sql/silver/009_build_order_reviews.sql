-- Build silver.order_reviews from bronze.olist_order_reviews.
-- Every source row is kept. is_canonical marks one row per reviewed order.
-- A failed check rolls this whole script back.

DROP TABLE IF EXISTS silver.order_reviews;

CREATE TABLE silver.order_reviews (
    review_id TEXT NOT NULL,
    order_id TEXT NOT NULL,
    review_score INTEGER NOT NULL,
    review_comment_title TEXT NULL,
    review_comment_message TEXT NULL,
    review_creation_date TIMESTAMP WITHOUT TIME ZONE NOT NULL,
    review_answer_timestamp TIMESTAMP WITHOUT TIME ZONE NOT NULL,
    is_canonical BOOLEAN NOT NULL,
    source_file_name TEXT NOT NULL,
    source_row_number BIGINT NOT NULL,
    transformed_at_utc TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT order_reviews_pkey PRIMARY KEY (review_id, order_id),
    CONSTRAINT order_reviews_source_row_key UNIQUE (source_row_number),
    CONSTRAINT order_reviews_score_range CHECK (review_score BETWEEN 1 AND 5)
);

-- btrim removes spaces only. Eighteen messages are blank because they contain
-- tabs or line breaks, so this trim removes every leading and trailing
-- whitespace character before an empty result becomes null.
WITH cleaned_reviews AS (
    SELECT
        NULLIF(btrim(review_id), '') AS review_id,
        NULLIF(btrim(order_id), '') AS order_id,
        NULLIF(btrim(review_score), '')::INTEGER AS review_score,
        NULLIF(regexp_replace(review_comment_title, '^\s+|\s+$', '', 'g'), '')
            AS review_comment_title,
        NULLIF(regexp_replace(review_comment_message, '^\s+|\s+$', '', 'g'), '')
            AS review_comment_message,
        NULLIF(btrim(review_creation_date), '')::TIMESTAMP WITHOUT TIME ZONE
            AS review_creation_date,
        NULLIF(btrim(review_answer_timestamp), '')::TIMESTAMP WITHOUT TIME ZONE
            AS review_answer_timestamp,
        NULLIF(btrim(source_file_name), '') AS source_file_name,
        source_row_number
    FROM bronze.olist_order_reviews
)
INSERT INTO silver.order_reviews (
    review_id,
    order_id,
    review_score,
    review_comment_title,
    review_comment_message,
    review_creation_date,
    review_answer_timestamp,
    is_canonical,
    source_file_name,
    source_row_number
)
SELECT
    review_id,
    order_id,
    review_score,
    review_comment_title,
    review_comment_message,
    review_creation_date,
    review_answer_timestamp,
    ROW_NUMBER() OVER (
        PARTITION BY order_id
        ORDER BY
            review_answer_timestamp DESC,
            review_creation_date DESC,
            source_row_number DESC
    ) = 1 AS is_canonical,
    source_file_name,
    source_row_number
FROM cleaned_reviews;

DO $order_reviews_checks$
DECLARE
    row_count BIGINT;
    order_count BIGINT;
    canonical_rows BIGINT;
    orders_without_one_canonical BIGINT;
    multi_review_orders BIGINT;
    title_nulls BIGINT;
    message_nulls BIGINT;
    answer_before_creation BIGINT;
    min_row BIGINT;
    max_row BIGINT;
    distinct_rows BIGINT;
    missing_order BIGINT;
BEGIN
    SELECT
        COUNT(*),
        COUNT(DISTINCT order_id),
        COUNT(*) FILTER (WHERE is_canonical),
        COUNT(*) FILTER (WHERE review_comment_title IS NULL),
        COUNT(*) FILTER (WHERE review_comment_message IS NULL),
        COUNT(*) FILTER (WHERE review_answer_timestamp < review_creation_date)
    INTO
        row_count,
        order_count,
        canonical_rows,
        title_nulls,
        message_nulls,
        answer_before_creation
    FROM silver.order_reviews;

    IF row_count <> 99224
        OR order_count <> 98673
        OR canonical_rows <> 98673
        OR title_nulls <> 87658
        OR message_nulls <> 58274
        OR answer_before_creation <> 0 THEN
        RAISE EXCEPTION 'review aggregate check failed';
    END IF;

    SELECT COUNT(*)
    INTO orders_without_one_canonical
    FROM (
        SELECT order_id
        FROM silver.order_reviews
        GROUP BY order_id
        HAVING COUNT(*) FILTER (WHERE is_canonical) <> 1
    ) AS canonical_gaps;

    SELECT COUNT(*)
    INTO multi_review_orders
    FROM (
        SELECT order_id
        FROM silver.order_reviews
        GROUP BY order_id
        HAVING COUNT(*) > 1
    ) AS repeated_orders;

    IF orders_without_one_canonical <> 0 OR multi_review_orders <> 547 THEN
        RAISE EXCEPTION
            'canonical review check failed: bad orders %, multi-review orders %',
            orders_without_one_canonical,
            multi_review_orders;
    END IF;

    SELECT MIN(source_row_number), MAX(source_row_number), COUNT(DISTINCT source_row_number)
    INTO min_row, max_row, distinct_rows
    FROM silver.order_reviews;

    IF min_row <> 1 OR max_row <> 99224 OR distinct_rows <> 99224 THEN
        RAISE EXCEPTION
            'review source_row_number check failed: min %, max %, distinct %',
            min_row, max_row, distinct_rows;
    END IF;

    SELECT COUNT(*)
    INTO missing_order
    FROM silver.order_reviews AS reviews
    LEFT JOIN bronze.olist_orders AS orders
        ON NULLIF(btrim(orders.order_id), '') = reviews.order_id
    WHERE orders.order_id IS NULL;

    IF missing_order <> 0 THEN
        RAISE EXCEPTION 'reviews without an order: %', missing_order;
    END IF;
END
$order_reviews_checks$;
