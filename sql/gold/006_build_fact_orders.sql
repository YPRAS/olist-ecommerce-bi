-- Build gold.fact_orders at one row per order.
-- Price, freight, and payment value stay off this fact.
-- Foreign keys are added only after the row checks pass.
-- Silver is only read. A failed check rolls this whole build back.

CREATE TABLE gold.fact_orders (
    order_id TEXT NOT NULL,
    customer_id TEXT NOT NULL,
    purchase_date_key INTEGER NOT NULL,
    delivered_customer_date_key INTEGER NULL,
    order_status TEXT NOT NULL,
    order_purchase_timestamp TIMESTAMP WITHOUT TIME ZONE NOT NULL,
    order_delivered_customer_date TIMESTAMP WITHOUT TIME ZONE NULL,
    order_estimated_delivery_date DATE NOT NULL,
    orders_placed SMALLINT NOT NULL,
    orders_delivered SMALLINT NOT NULL,
    orders_canceled SMALLINT NOT NULL,
    orders_unavailable SMALLINT NOT NULL,
    orders_in_progress SMALLINT NOT NULL,
    is_delivery_eligible SMALLINT NOT NULL,
    is_on_time SMALLINT NULL,
    is_late SMALLINT NULL,
    delivery_days NUMERIC(12, 4) NULL,
    delay_days NUMERIC(12, 4) NULL,
    has_negative_delivery_duration SMALLINT NOT NULL,
    review_score INTEGER NULL,
    is_reviewed SMALLINT NOT NULL,
    is_low_score SMALLINT NULL,
    delivered_purchase_sequence INTEGER NULL,
    is_subsequent_delivered_order SMALLINT NULL,
    source_row_number BIGINT NOT NULL,
    transformed_at_utc TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fact_orders_pkey PRIMARY KEY (order_id),
    CONSTRAINT fact_orders_source_row_key UNIQUE (source_row_number),
    CONSTRAINT fact_orders_placed_is_one CHECK (orders_placed = 1),
    CONSTRAINT fact_orders_status_flags CHECK (
        orders_delivered IN (0, 1)
        AND orders_canceled IN (0, 1)
        AND orders_unavailable IN (0, 1)
        AND orders_in_progress IN (0, 1)
        AND orders_delivered + orders_canceled
            + orders_unavailable + orders_in_progress = 1
    ),
    CONSTRAINT fact_orders_delivery_flags CHECK (
        is_delivery_eligible IN (0, 1)
        AND has_negative_delivery_duration IN (0, 1)
        AND (
            (
                is_delivery_eligible = 0
                AND is_on_time IS NULL
                AND is_late IS NULL
            )
            OR (
                is_delivery_eligible = 1
                AND is_on_time IN (0, 1)
                AND is_late IN (0, 1)
                AND is_on_time + is_late = 1
            )
        )
    ),
    CONSTRAINT fact_orders_duration_presence CHECK (
        (
            has_negative_delivery_duration = 1
            AND delivery_days IS NULL
        )
        OR (
            has_negative_delivery_duration = 0
            AND is_delivery_eligible = 0
            AND delivery_days IS NULL
        )
        OR (
            has_negative_delivery_duration = 0
            AND is_delivery_eligible = 1
            AND delivery_days >= 0
        )
    ),
    CONSTRAINT fact_orders_delay_presence CHECK (
        (is_late = 1 AND delay_days > 0)
        OR (COALESCE(is_late, 0) = 0 AND delay_days IS NULL)
    ),
    CONSTRAINT fact_orders_review_flags CHECK (
        is_reviewed IN (0, 1)
        AND (
            (
                is_reviewed = 0
                AND review_score IS NULL
                AND is_low_score IS NULL
            )
            OR (
                is_reviewed = 1
                AND review_score BETWEEN 1 AND 5
                AND is_low_score = CASE WHEN review_score <= 2 THEN 1 ELSE 0 END
            )
        )
    ),
    CONSTRAINT fact_orders_sequence_flags CHECK (
        (
            orders_delivered = 0
            AND delivered_purchase_sequence IS NULL
            AND is_subsequent_delivered_order IS NULL
        )
        OR (
            orders_delivered = 1
            AND delivered_purchase_sequence >= 1
            AND is_subsequent_delivered_order = CASE
                WHEN delivered_purchase_sequence > 1 THEN 1
                ELSE 0
            END
        )
    )
);

COMMENT ON TABLE gold.fact_orders IS
    'One row per order. Owns order counts, status flags, delivery, repeat sequence, and the canonical review score. Does not store item price, freight, or payment value.';

COMMENT ON COLUMN gold.fact_orders.order_id IS
    'Primary key and degenerate order identifier. One Silver order becomes one fact row.';
COMMENT ON COLUMN gold.fact_orders.customer_id IS
    'Foreign key to dim_customer. The order-level customer, not the person identifier.';
COMMENT ON COLUMN gold.fact_orders.purchase_date_key IS
    'Foreign key to dim_date. Active date role for commercial, status, repeat, and review measures.';
COMMENT ON COLUMN gold.fact_orders.delivered_customer_date_key IS
    'Foreign key to dim_date for a delivery-date trend. Null when the customer delivery timestamp is null. Inactive date role in Power BI.';
COMMENT ON COLUMN gold.fact_orders.order_status IS
    'Foreign key to dim_order_status. The eight Silver statuses are unchanged.';
COMMENT ON COLUMN gold.fact_orders.order_purchase_timestamp IS
    'Purchase timestamp copied from Silver. Date basis for this fact.';
COMMENT ON COLUMN gold.fact_orders.order_delivered_customer_date IS
    'Customer delivery timestamp copied from Silver. Null when Silver has no value.';
COMMENT ON COLUMN gold.fact_orders.order_estimated_delivery_date IS
    'Estimated delivery date copied from Silver. The on-time flag compares calendar dates with this column.';
COMMENT ON COLUMN gold.fact_orders.orders_placed IS
    'Always 1, so a report can sum placed orders without counting item or payment rows.';
COMMENT ON COLUMN gold.fact_orders.orders_delivered IS
    '1 when order_status is delivered, otherwise 0. This includes delivered orders that have no customer delivery timestamp.';
COMMENT ON COLUMN gold.fact_orders.orders_canceled IS
    '1 when order_status is canceled, otherwise 0. Unavailable orders are not included.';
COMMENT ON COLUMN gold.fact_orders.orders_unavailable IS
    '1 when order_status is unavailable, otherwise 0.';
COMMENT ON COLUMN gold.fact_orders.orders_in_progress IS
    '1 when the status is created, approved, invoiced, processing, or shipped. These orders had not reached a final status in the extract.';
COMMENT ON COLUMN gold.fact_orders.is_delivery_eligible IS
    '1 when the order is delivered and has a customer delivery timestamp. The denominator for on-time and late rates.';
COMMENT ON COLUMN gold.fact_orders.is_on_time IS
    '1 when the customer delivery calendar date is on or before the estimated date. Null when the order is not delivery-eligible.';
COMMENT ON COLUMN gold.fact_orders.is_late IS
    '1 when the customer delivery calendar date is after the estimated date. Null when the order is not delivery-eligible.';
COMMENT ON COLUMN gold.fact_orders.delivery_days IS
    'Decimal days from purchase to customer delivery. Null when the timestamp is missing or the duration is negative. Average this column over the rows where it is present.';
COMMENT ON COLUMN gold.fact_orders.delay_days IS
    'Decimal days from the estimated date at midnight to the customer delivery timestamp. Stored only for late orders. This is the late-only delay, not the delivery time.';
COMMENT ON COLUMN gold.fact_orders.has_negative_delivery_duration IS
    '1 when a delivered order has a customer timestamp before the purchase timestamp. Those rows are excluded from delivery_days.';
COMMENT ON COLUMN gold.fact_orders.review_score IS
    'Canonical review score from 1 through 5. Null when the order has no canonical review. Non-canonical review rows are not loaded.';
COMMENT ON COLUMN gold.fact_orders.is_reviewed IS
    '1 when a canonical review score is present, otherwise 0. Review response rate uses this flag on delivered orders.';
COMMENT ON COLUMN gold.fact_orders.is_low_score IS
    '1 when the canonical score is 1 or 2, 0 when it is 3 to 5, and null when the order has no review.';
COMMENT ON COLUMN gold.fact_orders.delivered_purchase_sequence IS
    'Position of this delivered order among the person''s delivered orders, ordered by purchase timestamp and order_id. Null when the order is not delivered.';
COMMENT ON COLUMN gold.fact_orders.is_subsequent_delivered_order IS
    '1 when delivered_purchase_sequence is greater than 1, 0 for the person''s first delivered order, and null when the order is not delivered.';
COMMENT ON COLUMN gold.fact_orders.source_row_number IS
    'Source row number copied from silver.orders so the Gold row can be traced.';
COMMENT ON COLUMN gold.fact_orders.transformed_at_utc IS
    'Time when this Gold row was built.';

WITH canonical_reviews AS (
    SELECT
        order_id,
        review_score
    FROM silver.order_reviews
    WHERE is_canonical
),
order_base AS (
    SELECT
        orders.order_id,
        orders.customer_id,
        orders.order_status,
        orders.order_purchase_timestamp,
        orders.order_delivered_customer_date,
        orders.order_estimated_delivery_date,
        orders.source_row_number,
        customers.customer_unique_id,
        reviews.review_score
    FROM silver.orders AS orders
    JOIN silver.customers AS customers
        ON customers.customer_id = orders.customer_id
    LEFT JOIN canonical_reviews AS reviews
        ON reviews.order_id = orders.order_id
),
sequenced AS (
    SELECT
        order_base.*,
        CASE
            WHEN order_status = 'delivered' THEN ROW_NUMBER() OVER (
                PARTITION BY customer_unique_id, (order_status = 'delivered')
                ORDER BY order_purchase_timestamp, order_id
            )
        END AS delivered_purchase_sequence
    FROM order_base
)
INSERT INTO gold.fact_orders (
    order_id,
    customer_id,
    purchase_date_key,
    delivered_customer_date_key,
    order_status,
    order_purchase_timestamp,
    order_delivered_customer_date,
    order_estimated_delivery_date,
    orders_placed,
    orders_delivered,
    orders_canceled,
    orders_unavailable,
    orders_in_progress,
    is_delivery_eligible,
    is_on_time,
    is_late,
    delivery_days,
    delay_days,
    has_negative_delivery_duration,
    review_score,
    is_reviewed,
    is_low_score,
    delivered_purchase_sequence,
    is_subsequent_delivered_order,
    source_row_number
)
SELECT
    order_id,
    customer_id,
    TO_CHAR(order_purchase_timestamp, 'YYYYMMDD')::INTEGER,
    CASE
        WHEN order_delivered_customer_date IS NULL THEN NULL
        ELSE TO_CHAR(order_delivered_customer_date, 'YYYYMMDD')::INTEGER
    END,
    order_status,
    order_purchase_timestamp,
    order_delivered_customer_date,
    order_estimated_delivery_date,
    1,
    CASE WHEN order_status = 'delivered' THEN 1 ELSE 0 END,
    CASE WHEN order_status = 'canceled' THEN 1 ELSE 0 END,
    CASE WHEN order_status = 'unavailable' THEN 1 ELSE 0 END,
    CASE
        WHEN order_status IN (
            'created', 'approved', 'invoiced', 'processing', 'shipped'
        ) THEN 1
        ELSE 0
    END,
    CASE
        WHEN order_status = 'delivered' AND order_delivered_customer_date IS NOT NULL THEN 1
        ELSE 0
    END,
    CASE
        WHEN order_status <> 'delivered' OR order_delivered_customer_date IS NULL THEN NULL
        WHEN order_delivered_customer_date::DATE <= order_estimated_delivery_date THEN 1
        ELSE 0
    END,
    CASE
        WHEN order_status <> 'delivered' OR order_delivered_customer_date IS NULL THEN NULL
        WHEN order_delivered_customer_date::DATE > order_estimated_delivery_date THEN 1
        ELSE 0
    END,
    CASE
        WHEN order_status = 'delivered'
            AND order_delivered_customer_date IS NOT NULL
            AND order_delivered_customer_date >= order_purchase_timestamp
            THEN ROUND(
                (
                    EXTRACT(EPOCH FROM (
                        order_delivered_customer_date - order_purchase_timestamp
                    )) / 86400
                )::NUMERIC,
                4
            )
        ELSE NULL
    END,
    CASE
        WHEN order_status = 'delivered'
            AND order_delivered_customer_date IS NOT NULL
            AND order_delivered_customer_date::DATE > order_estimated_delivery_date
            THEN ROUND(
                (
                    EXTRACT(EPOCH FROM (
                        order_delivered_customer_date
                        - order_estimated_delivery_date::TIMESTAMP
                    )) / 86400
                )::NUMERIC,
                4
            )
        ELSE NULL
    END,
    CASE
        WHEN order_status = 'delivered'
            AND order_delivered_customer_date IS NOT NULL
            AND order_delivered_customer_date < order_purchase_timestamp
            THEN 1
        ELSE 0
    END,
    review_score,
    CASE WHEN review_score IS NULL THEN 0 ELSE 1 END,
    CASE
        WHEN review_score IS NULL THEN NULL
        WHEN review_score <= 2 THEN 1
        ELSE 0
    END,
    delivered_purchase_sequence,
    CASE
        WHEN delivered_purchase_sequence IS NULL THEN NULL
        WHEN delivered_purchase_sequence > 1 THEN 1
        ELSE 0
    END,
    source_row_number
FROM sequenced;

DO $fact_orders_checks$
DECLARE
    row_count BIGINT;
    distinct_orders BIGINT;
    silver_mismatch BIGINT;
    status_mismatch BIGINT;
    delivery_mismatch BIGINT;
    negative_durations BIGINT;
    eligible_orders BIGINT;
    review_mismatch BIGINT;
    sequence_mismatch BIGINT;
    sequence_gaps BIGINT;
    key_mismatch BIGINT;
BEGIN
    SELECT COUNT(*), COUNT(DISTINCT order_id)
    INTO row_count, distinct_orders
    FROM gold.fact_orders;

    IF row_count <> 99441 OR distinct_orders <> 99441 THEN
        RAISE EXCEPTION
            'fact_orders key check failed: rows %, distinct order_id %',
            row_count,
            distinct_orders;
    END IF;

    SELECT COUNT(*)
    INTO silver_mismatch
    FROM gold.fact_orders AS facts
    FULL JOIN silver.orders AS orders
        ON orders.order_id = facts.order_id
    WHERE facts.order_id IS NULL
        OR orders.order_id IS NULL
        OR facts.customer_id IS DISTINCT FROM orders.customer_id
        OR facts.order_status IS DISTINCT FROM orders.order_status
        OR facts.order_purchase_timestamp IS DISTINCT FROM orders.order_purchase_timestamp
        OR facts.order_delivered_customer_date IS DISTINCT FROM orders.order_delivered_customer_date
        OR facts.order_estimated_delivery_date IS DISTINCT FROM orders.order_estimated_delivery_date
        OR facts.source_row_number IS DISTINCT FROM orders.source_row_number;

    IF silver_mismatch <> 0 THEN
        RAISE EXCEPTION
            'fact_orders does not match silver.orders: %',
            silver_mismatch;
    END IF;

    SELECT COUNT(*)
    INTO status_mismatch
    FROM (
        SELECT
            SUM(orders_delivered) AS orders_delivered,
            SUM(orders_canceled) AS orders_canceled,
            SUM(orders_unavailable) AS orders_unavailable,
            SUM(orders_in_progress) AS orders_in_progress
        FROM gold.fact_orders
    ) AS actual
    WHERE actual.orders_delivered <> 96478
        OR actual.orders_canceled <> 625
        OR actual.orders_unavailable <> 609
        OR actual.orders_in_progress <> 1729;

    IF status_mismatch <> 0 THEN
        RAISE EXCEPTION 'fact_orders status flag sums do not match the profiled counts';
    END IF;

    SELECT
        COUNT(*) FILTER (
            WHERE is_delivery_eligible IS DISTINCT FROM CASE
                WHEN order_status = 'delivered'
                    AND order_delivered_customer_date IS NOT NULL THEN 1
                ELSE 0
            END
            OR is_on_time IS DISTINCT FROM CASE
                WHEN order_status <> 'delivered'
                    OR order_delivered_customer_date IS NULL THEN NULL
                WHEN order_delivered_customer_date::DATE
                    <= order_estimated_delivery_date THEN 1
                ELSE 0
            END
            OR is_late IS DISTINCT FROM CASE
                WHEN order_status <> 'delivered'
                    OR order_delivered_customer_date IS NULL THEN NULL
                WHEN order_delivered_customer_date::DATE
                    > order_estimated_delivery_date THEN 1
                ELSE 0
            END
            OR delivery_days IS DISTINCT FROM CASE
                WHEN order_status = 'delivered'
                    AND order_delivered_customer_date IS NOT NULL
                    AND order_delivered_customer_date >= order_purchase_timestamp
                    THEN ROUND(
                        (
                            EXTRACT(EPOCH FROM (
                                order_delivered_customer_date - order_purchase_timestamp
                            )) / 86400
                        )::NUMERIC,
                        4
                    )
                ELSE NULL
            END
            OR delay_days IS DISTINCT FROM CASE
                WHEN order_status = 'delivered'
                    AND order_delivered_customer_date IS NOT NULL
                    AND order_delivered_customer_date::DATE
                        > order_estimated_delivery_date
                    THEN ROUND(
                        (
                            EXTRACT(EPOCH FROM (
                                order_delivered_customer_date
                                - order_estimated_delivery_date::TIMESTAMP
                            )) / 86400
                        )::NUMERIC,
                        4
                    )
                ELSE NULL
            END
            OR has_negative_delivery_duration IS DISTINCT FROM CASE
                WHEN order_status = 'delivered'
                    AND order_delivered_customer_date IS NOT NULL
                    AND order_delivered_customer_date < order_purchase_timestamp
                    THEN 1
                ELSE 0
            END
        ),
        COALESCE(SUM(has_negative_delivery_duration), 0),
        COALESCE(SUM(is_delivery_eligible), 0)
    INTO delivery_mismatch, negative_durations, eligible_orders
    FROM gold.fact_orders;

    IF delivery_mismatch <> 0
        OR negative_durations <> 0
        OR eligible_orders <> 96470 THEN
        RAISE EXCEPTION
            'fact_orders delivery check failed: mismatched %, negative %, eligible %',
            delivery_mismatch,
            negative_durations,
            eligible_orders;
    END IF;

    SELECT COUNT(*)
    INTO review_mismatch
    FROM gold.fact_orders AS facts
    FULL JOIN (
        SELECT order_id, review_score
        FROM silver.order_reviews
        WHERE is_canonical
    ) AS reviews
        ON reviews.order_id = facts.order_id
    WHERE facts.order_id IS NULL
        OR facts.review_score IS DISTINCT FROM reviews.review_score
        OR facts.is_reviewed IS DISTINCT FROM CASE
            WHEN reviews.order_id IS NULL THEN 0
            ELSE 1
        END;

    IF review_mismatch <> 0 THEN
        RAISE EXCEPTION
            'fact_orders canonical review check failed: %',
            review_mismatch;
    END IF;

    IF (
        SELECT COALESCE(SUM(is_reviewed), 0)
        FROM gold.fact_orders
    ) <> 98673 THEN
        RAISE EXCEPTION 'fact_orders reviewed-order count is not 98673';
    END IF;

    SELECT COUNT(*)
    INTO sequence_mismatch
    FROM gold.fact_orders AS facts
    JOIN (
        SELECT
            orders.order_id,
            CASE
                WHEN orders.order_status = 'delivered' THEN ROW_NUMBER() OVER (
                    PARTITION BY customers.customer_unique_id,
                        (orders.order_status = 'delivered')
                    ORDER BY orders.order_purchase_timestamp, orders.order_id
                )
            END AS delivered_purchase_sequence
        FROM silver.orders AS orders
        JOIN silver.customers AS customers
            ON customers.customer_id = orders.customer_id
    ) AS expected
        ON expected.order_id = facts.order_id
    WHERE facts.delivered_purchase_sequence
        IS DISTINCT FROM expected.delivered_purchase_sequence;

    IF sequence_mismatch <> 0 THEN
        RAISE EXCEPTION
            'fact_orders delivered sequence does not match the person window: %',
            sequence_mismatch;
    END IF;

    SELECT COUNT(*)
    INTO sequence_gaps
    FROM (
        SELECT customers.customer_unique_id
        FROM gold.fact_orders AS facts
        JOIN gold.dim_customer AS customers
            ON customers.customer_id = facts.customer_id
        WHERE facts.delivered_purchase_sequence IS NOT NULL
        GROUP BY customers.customer_unique_id
        HAVING MIN(facts.delivered_purchase_sequence) <> 1
            OR MAX(facts.delivered_purchase_sequence) <> COUNT(*)
            OR COUNT(*) <> COUNT(DISTINCT facts.delivered_purchase_sequence)
    ) AS gaps;

    IF sequence_gaps <> 0 THEN
        RAISE EXCEPTION
            'fact_orders delivered sequence has a gap or duplicate: % people',
            sequence_gaps;
    END IF;

    SELECT COUNT(*)
    INTO key_mismatch
    FROM gold.fact_orders AS facts
    LEFT JOIN gold.dim_customer AS customers
        ON customers.customer_id = facts.customer_id
    LEFT JOIN gold.dim_date AS purchase_dates
        ON purchase_dates.date_key = facts.purchase_date_key
    LEFT JOIN gold.dim_date AS delivery_dates
        ON delivery_dates.date_key = facts.delivered_customer_date_key
    LEFT JOIN gold.dim_order_status AS statuses
        ON statuses.order_status = facts.order_status
    WHERE customers.customer_id IS NULL
        OR purchase_dates.date_key IS NULL
        OR facts.purchase_date_key
            IS DISTINCT FROM TO_CHAR(facts.order_purchase_timestamp, 'YYYYMMDD')::INTEGER
        OR statuses.order_status IS NULL
        OR (
            facts.order_delivered_customer_date IS NULL
            AND facts.delivered_customer_date_key IS NOT NULL
        )
        OR (
            facts.order_delivered_customer_date IS NOT NULL
            AND (
                delivery_dates.date_key IS NULL
                OR facts.delivered_customer_date_key IS DISTINCT FROM
                    TO_CHAR(facts.order_delivered_customer_date, 'YYYYMMDD')::INTEGER
            )
        );

    IF key_mismatch <> 0 THEN
        RAISE EXCEPTION
            'fact_orders dimension keys do not match the dimension rows: %',
            key_mismatch;
    END IF;
END
$fact_orders_checks$;

ALTER TABLE gold.fact_orders
    ADD CONSTRAINT fact_orders_customer_id_fkey
        FOREIGN KEY (customer_id) REFERENCES gold.dim_customer (customer_id),
    ADD CONSTRAINT fact_orders_purchase_date_key_fkey
        FOREIGN KEY (purchase_date_key) REFERENCES gold.dim_date (date_key),
    ADD CONSTRAINT fact_orders_delivered_customer_date_key_fkey
        FOREIGN KEY (delivered_customer_date_key) REFERENCES gold.dim_date (date_key),
    ADD CONSTRAINT fact_orders_order_status_fkey
        FOREIGN KEY (order_status) REFERENCES gold.dim_order_status (order_status);
