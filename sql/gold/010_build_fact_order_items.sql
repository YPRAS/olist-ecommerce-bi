-- Build gold.fact_order_items at one row per order item.
-- Price and freight stay separate. Payment value is not loaded.
-- Delivery and review flags are copied from the order and are not additive.
-- Foreign keys are added only after the row checks pass.
-- Silver and the order fact are only read. A failed check rolls this build back.

CREATE TABLE gold.fact_order_items (
    order_id TEXT NOT NULL,
    order_item_id INTEGER NOT NULL,
    customer_id TEXT NOT NULL,
    purchase_date_key INTEGER NOT NULL,
    order_status TEXT NOT NULL,
    product_id TEXT NOT NULL,
    seller_id TEXT NOT NULL,
    price NUMERIC(10, 2) NOT NULL,
    freight_value NUMERIC(10, 2) NOT NULL,
    unit_count SMALLINT NOT NULL,
    is_delivery_eligible SMALLINT NOT NULL,
    is_on_time SMALLINT NULL,
    is_late SMALLINT NULL,
    is_reviewed SMALLINT NOT NULL,
    is_low_score SMALLINT NULL,
    source_row_number BIGINT NOT NULL,
    transformed_at_utc TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fact_order_items_pkey PRIMARY KEY (order_id, order_item_id),
    CONSTRAINT fact_order_items_source_row_key UNIQUE (source_row_number),
    CONSTRAINT fact_order_items_price_positive CHECK (price > 0),
    CONSTRAINT fact_order_items_freight_nonnegative CHECK (freight_value >= 0),
    CONSTRAINT fact_order_items_unit_count_is_one CHECK (unit_count = 1),
    CONSTRAINT fact_order_items_copied_flags CHECK (
        is_delivery_eligible IN (0, 1)
        AND is_reviewed IN (0, 1)
        AND (is_on_time IS NULL OR is_on_time IN (0, 1))
        AND (is_late IS NULL OR is_late IN (0, 1))
        AND (is_low_score IS NULL OR is_low_score IN (0, 1))
    )
);

COMMENT ON TABLE gold.fact_order_items IS
    'One row per order item. Owns merchandise price, freight, and units. Copied order flags repeat on every item of the order and must be used with distinct order_id, not summed.';

COMMENT ON COLUMN gold.fact_order_items.order_id IS
    'Part of the primary key. Identifies the order this item belongs to.';
COMMENT ON COLUMN gold.fact_order_items.order_item_id IS
    'Part of the primary key. Item sequence within the order. It is not unique on its own.';
COMMENT ON COLUMN gold.fact_order_items.customer_id IS
    'Foreign key to dim_customer. Copied from the order so customer state can filter item value.';
COMMENT ON COLUMN gold.fact_order_items.purchase_date_key IS
    'Foreign key to dim_date. Copied from the order. This is the purchase-date role.';
COMMENT ON COLUMN gold.fact_order_items.order_status IS
    'Foreign key to dim_order_status. Copied from the order. Delivered merchandise value keeps rows whose status is delivered.';
COMMENT ON COLUMN gold.fact_order_items.product_id IS
    'Foreign key to dim_product.';
COMMENT ON COLUMN gold.fact_order_items.seller_id IS
    'Foreign key to dim_seller. A multi-seller order has one row for each seller item and counts in each seller.';
COMMENT ON COLUMN gold.fact_order_items.price IS
    'Item merchandise value in BRL. The delivered sum of this column is Delivered Merchandise Value. Freight is not included.';
COMMENT ON COLUMN gold.fact_order_items.freight_value IS
    'Item freight in BRL. Zero stays zero. This is a separate measure from price.';
COMMENT ON COLUMN gold.fact_order_items.unit_count IS
    'Always 1. One item row is one unit. Delivered units are the sum of this column where order_status is delivered.';
COMMENT ON COLUMN gold.fact_order_items.is_delivery_eligible IS
    'Copied from fact_orders onto every item of the order. Count distinct order_id. Do not sum this flag.';
COMMENT ON COLUMN gold.fact_order_items.is_on_time IS
    'Copied from fact_orders onto every item of the order. Count distinct order_id. Do not sum this flag.';
COMMENT ON COLUMN gold.fact_order_items.is_late IS
    'Copied from fact_orders onto every item of the order. Count distinct order_id. Do not sum this flag.';
COMMENT ON COLUMN gold.fact_order_items.is_reviewed IS
    'Copied from fact_orders onto every item of the order. Count distinct order_id. Do not sum this flag.';
COMMENT ON COLUMN gold.fact_order_items.is_low_score IS
    'Copied from fact_orders onto every item of the order. Count distinct order_id. The review score itself stays on fact_orders.';
COMMENT ON COLUMN gold.fact_order_items.source_row_number IS
    'Source row number copied from silver.order_items so the Gold row can be traced.';
COMMENT ON COLUMN gold.fact_order_items.transformed_at_utc IS
    'Time when this Gold row was built.';

INSERT INTO gold.fact_order_items (
    order_id,
    order_item_id,
    customer_id,
    purchase_date_key,
    order_status,
    product_id,
    seller_id,
    price,
    freight_value,
    unit_count,
    is_delivery_eligible,
    is_on_time,
    is_late,
    is_reviewed,
    is_low_score,
    source_row_number
)
SELECT
    items.order_id,
    items.order_item_id,
    orders.customer_id,
    orders.purchase_date_key,
    orders.order_status,
    items.product_id,
    items.seller_id,
    items.price,
    items.freight_value,
    1,
    orders.is_delivery_eligible,
    orders.is_on_time,
    orders.is_late,
    orders.is_reviewed,
    orders.is_low_score,
    items.source_row_number
FROM silver.order_items AS items
JOIN gold.fact_orders AS orders
    ON orders.order_id = items.order_id;

DO $fact_order_items_checks$
DECLARE
    row_count BIGINT;
    distinct_orders BIGINT;
    silver_mismatch BIGINT;
    sequence_gaps BIGINT;
    zero_freight BIGINT;
    order_attribute_mismatch BIGINT;
    orders_without_items BIGINT;
    multi_seller_orders BIGINT;
    delivered_price_mismatch BIGINT;
    key_mismatch BIGINT;
BEGIN
    SELECT COUNT(*), COUNT(DISTINCT order_id)
    INTO row_count, distinct_orders
    FROM gold.fact_order_items;

    IF row_count <> 112650 OR distinct_orders <> 98666 THEN
        RAISE EXCEPTION
            'fact_order_items key check failed: rows %, orders %',
            row_count,
            distinct_orders;
    END IF;

    SELECT COUNT(*)
    INTO silver_mismatch
    FROM gold.fact_order_items AS facts
    FULL JOIN silver.order_items AS items
        ON items.order_id = facts.order_id
        AND items.order_item_id = facts.order_item_id
    WHERE facts.order_id IS NULL
        OR items.order_id IS NULL
        OR facts.product_id IS DISTINCT FROM items.product_id
        OR facts.seller_id IS DISTINCT FROM items.seller_id
        OR facts.price IS DISTINCT FROM items.price
        OR facts.freight_value IS DISTINCT FROM items.freight_value
        OR facts.source_row_number IS DISTINCT FROM items.source_row_number;

    IF silver_mismatch <> 0 THEN
        RAISE EXCEPTION
            'fact_order_items does not match silver.order_items: %',
            silver_mismatch;
    END IF;

    SELECT COUNT(*)
    INTO sequence_gaps
    FROM (
        SELECT order_id
        FROM gold.fact_order_items
        GROUP BY order_id
        HAVING MIN(order_item_id) <> 1
            OR MAX(order_item_id) <> COUNT(*)
            OR COUNT(*) <> COUNT(DISTINCT order_item_id)
    ) AS gaps;

    IF sequence_gaps <> 0 THEN
        RAISE EXCEPTION
            'fact_order_items item sequence has a gap or duplicate: % orders',
            sequence_gaps;
    END IF;

    SELECT COUNT(*)
    INTO zero_freight
    FROM gold.fact_order_items
    WHERE freight_value = 0;

    IF zero_freight <> 383 THEN
        RAISE EXCEPTION
            'fact_order_items zero-freight check failed: %',
            zero_freight;
    END IF;

    SELECT COUNT(*)
    INTO order_attribute_mismatch
    FROM gold.fact_order_items AS items
    JOIN gold.fact_orders AS orders
        ON orders.order_id = items.order_id
    WHERE items.customer_id IS DISTINCT FROM orders.customer_id
        OR items.purchase_date_key IS DISTINCT FROM orders.purchase_date_key
        OR items.order_status IS DISTINCT FROM orders.order_status
        OR items.is_delivery_eligible IS DISTINCT FROM orders.is_delivery_eligible
        OR items.is_on_time IS DISTINCT FROM orders.is_on_time
        OR items.is_late IS DISTINCT FROM orders.is_late
        OR items.is_reviewed IS DISTINCT FROM orders.is_reviewed
        OR items.is_low_score IS DISTINCT FROM orders.is_low_score;

    IF order_attribute_mismatch <> 0 THEN
        RAISE EXCEPTION
            'fact_order_items copied order attributes do not match fact_orders: %',
            order_attribute_mismatch;
    END IF;

    SELECT COUNT(*)
    INTO orders_without_items
    FROM gold.fact_orders AS orders
    LEFT JOIN gold.fact_order_items AS items
        ON items.order_id = orders.order_id
    WHERE items.order_id IS NULL;

    IF orders_without_items <> 775 THEN
        RAISE EXCEPTION
            'orders without item rows check failed: %',
            orders_without_items;
    END IF;

    SELECT COUNT(*)
    INTO multi_seller_orders
    FROM (
        SELECT order_id
        FROM gold.fact_order_items
        GROUP BY order_id
        HAVING COUNT(DISTINCT seller_id) > 1
    ) AS multi_seller;

    IF multi_seller_orders <> 1278 THEN
        RAISE EXCEPTION
            'multi-seller order check failed: %',
            multi_seller_orders;
    END IF;

    SELECT COUNT(*)
    INTO delivered_price_mismatch
    FROM (
        SELECT COALESCE(SUM(price), 0) AS delivered_price
        FROM gold.fact_order_items
        WHERE order_status = 'delivered'
    ) AS gold_price
    CROSS JOIN (
        SELECT COALESCE(SUM(items.price), 0) AS delivered_price
        FROM silver.order_items AS items
        JOIN silver.orders AS orders
            ON orders.order_id = items.order_id
        WHERE orders.order_status = 'delivered'
    ) AS silver_price
    WHERE gold_price.delivered_price IS DISTINCT FROM silver_price.delivered_price;

    IF delivered_price_mismatch <> 0 THEN
        RAISE EXCEPTION
            'delivered merchandise value does not match Silver item price';
    END IF;

    SELECT COUNT(*)
    INTO key_mismatch
    FROM gold.fact_order_items AS items
    LEFT JOIN gold.dim_customer AS customers
        ON customers.customer_id = items.customer_id
    LEFT JOIN gold.dim_date AS purchase_dates
        ON purchase_dates.date_key = items.purchase_date_key
    LEFT JOIN gold.dim_order_status AS statuses
        ON statuses.order_status = items.order_status
    LEFT JOIN gold.dim_product AS products
        ON products.product_id = items.product_id
    LEFT JOIN gold.dim_seller AS sellers
        ON sellers.seller_id = items.seller_id
    WHERE customers.customer_id IS NULL
        OR purchase_dates.date_key IS NULL
        OR statuses.order_status IS NULL
        OR products.product_id IS NULL
        OR sellers.seller_id IS NULL;

    IF key_mismatch <> 0 THEN
        RAISE EXCEPTION
            'fact_order_items dimension keys do not match the dimension rows: %',
            key_mismatch;
    END IF;
END
$fact_order_items_checks$;

ALTER TABLE gold.fact_order_items
    ADD CONSTRAINT fact_order_items_customer_id_fkey
        FOREIGN KEY (customer_id) REFERENCES gold.dim_customer (customer_id),
    ADD CONSTRAINT fact_order_items_purchase_date_key_fkey
        FOREIGN KEY (purchase_date_key) REFERENCES gold.dim_date (date_key),
    ADD CONSTRAINT fact_order_items_order_status_fkey
        FOREIGN KEY (order_status) REFERENCES gold.dim_order_status (order_status),
    ADD CONSTRAINT fact_order_items_product_id_fkey
        FOREIGN KEY (product_id) REFERENCES gold.dim_product (product_id),
    ADD CONSTRAINT fact_order_items_seller_id_fkey
        FOREIGN KEY (seller_id) REFERENCES gold.dim_seller (seller_id);
