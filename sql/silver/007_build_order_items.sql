-- Build silver.order_items from bronze.olist_order_items.
-- Bronze is only read. A failed check rolls this whole script back.

DROP TABLE IF EXISTS silver.order_items;

CREATE TABLE silver.order_items (
    order_id TEXT NOT NULL,
    order_item_id INTEGER NOT NULL,
    product_id TEXT NOT NULL,
    seller_id TEXT NOT NULL,
    shipping_limit_date TIMESTAMP WITHOUT TIME ZONE NOT NULL,
    price NUMERIC(10, 2) NOT NULL,
    freight_value NUMERIC(10, 2) NOT NULL,
    source_file_name TEXT NOT NULL,
    source_row_number BIGINT NOT NULL,
    transformed_at_utc TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT order_items_pkey PRIMARY KEY (order_id, order_item_id),
    CONSTRAINT order_items_source_row_key UNIQUE (source_row_number),
    CONSTRAINT order_items_price_positive CHECK (price > 0),
    CONSTRAINT order_items_freight_nonnegative CHECK (freight_value >= 0)
);

INSERT INTO silver.order_items (
    order_id,
    order_item_id,
    product_id,
    seller_id,
    shipping_limit_date,
    price,
    freight_value,
    source_file_name,
    source_row_number
)
SELECT
    NULLIF(btrim(order_id), ''),
    NULLIF(btrim(order_item_id), '')::INTEGER,
    NULLIF(btrim(product_id), ''),
    NULLIF(btrim(seller_id), ''),
    NULLIF(btrim(shipping_limit_date), '')::TIMESTAMP WITHOUT TIME ZONE,
    NULLIF(btrim(price), '')::NUMERIC(10, 2),
    NULLIF(btrim(freight_value), '')::NUMERIC(10, 2),
    NULLIF(btrim(source_file_name), ''),
    source_row_number
FROM bronze.olist_order_items;

DO $order_items_checks$
DECLARE
    row_count BIGINT;
    order_count BIGINT;
    min_row BIGINT;
    max_row BIGINT;
    distinct_rows BIGINT;
    sequence_gaps BIGINT;
    zero_freight BIGINT;
    shipping_2020 BIGINT;
    missing_order BIGINT;
    missing_product BIGINT;
    missing_seller BIGINT;
BEGIN
    SELECT COUNT(*), COUNT(DISTINCT order_id)
    INTO row_count, order_count
    FROM silver.order_items;

    IF row_count <> 112650 OR order_count <> 98666 THEN
        RAISE EXCEPTION
            'order item grain check failed: rows %, orders %',
            row_count,
            order_count;
    END IF;

    SELECT COUNT(*)
    INTO sequence_gaps
    FROM (
        SELECT order_id
        FROM silver.order_items
        GROUP BY order_id
        HAVING MIN(order_item_id) <> 1
            OR MAX(order_item_id) <> COUNT(*)
            OR COUNT(*) <> COUNT(DISTINCT order_item_id)
    ) AS gaps;

    IF sequence_gaps <> 0 THEN
        RAISE EXCEPTION
            'order item sequences are not 1 through the item count: %',
            sequence_gaps;
    END IF;

    SELECT
        COUNT(*) FILTER (WHERE freight_value = 0),
        COUNT(*) FILTER (WHERE EXTRACT(YEAR FROM shipping_limit_date) = 2020)
    INTO zero_freight, shipping_2020
    FROM silver.order_items;

    IF zero_freight <> 383 OR shipping_2020 <> 4 THEN
        RAISE EXCEPTION
            'order item value counts changed: zero freight %, shipping year 2020 %',
            zero_freight,
            shipping_2020;
    END IF;

    SELECT MIN(source_row_number), MAX(source_row_number), COUNT(DISTINCT source_row_number)
    INTO min_row, max_row, distinct_rows
    FROM silver.order_items;

    IF min_row <> 1 OR max_row <> 112650 OR distinct_rows <> 112650 THEN
        RAISE EXCEPTION
            'order item source_row_number check failed: min %, max %, distinct %',
            min_row, max_row, distinct_rows;
    END IF;

    SELECT
        COUNT(*) FILTER (WHERE orders.order_id IS NULL),
        COUNT(*) FILTER (WHERE products.product_id IS NULL),
        COUNT(*) FILTER (WHERE sellers.seller_id IS NULL)
    INTO missing_order, missing_product, missing_seller
    FROM silver.order_items AS items
    LEFT JOIN bronze.olist_orders AS orders
        ON NULLIF(btrim(orders.order_id), '') = items.order_id
    LEFT JOIN bronze.olist_products AS products
        ON NULLIF(btrim(products.product_id), '') = items.product_id
    LEFT JOIN bronze.olist_sellers AS sellers
        ON NULLIF(btrim(sellers.seller_id), '') = items.seller_id;

    IF missing_order <> 0 OR missing_product <> 0 OR missing_seller <> 0 THEN
        RAISE EXCEPTION
            'order item parent check failed: orders %, products %, sellers %',
            missing_order,
            missing_product,
            missing_seller;
    END IF;
END
$order_items_checks$;
