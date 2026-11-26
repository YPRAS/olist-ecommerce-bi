-- Build gold.fact_payments at one row per payment sequence.
-- Payment value stays separate from item price and freight.
-- Foreign keys are added only after the row checks pass.
-- Silver and the order fact are only read. A failed check rolls this build back.

CREATE TABLE gold.fact_payments (
    order_id TEXT NOT NULL,
    payment_sequential INTEGER NOT NULL,
    customer_id TEXT NOT NULL,
    purchase_date_key INTEGER NOT NULL,
    order_status TEXT NOT NULL,
    payment_type TEXT NOT NULL,
    payment_installments INTEGER NOT NULL,
    payment_value NUMERIC(12, 2) NOT NULL,
    payment_row_count SMALLINT NOT NULL,
    source_row_number BIGINT NOT NULL,
    transformed_at_utc TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fact_payments_pkey PRIMARY KEY (order_id, payment_sequential),
    CONSTRAINT fact_payments_source_row_key UNIQUE (source_row_number),
    CONSTRAINT fact_payments_installments_range CHECK (
        payment_installments BETWEEN 0 AND 24
    ),
    CONSTRAINT fact_payments_value_nonnegative CHECK (payment_value >= 0),
    CONSTRAINT fact_payments_row_count_is_one CHECK (payment_row_count = 1)
);

COMMENT ON TABLE gold.fact_payments IS
    'One row per payment sequence inside an order. Owns payment value. This amount is not merchandise price and is not accounting revenue.';

COMMENT ON COLUMN gold.fact_payments.order_id IS
    'Part of the primary key. Identifies the order this payment belongs to.';
COMMENT ON COLUMN gold.fact_payments.payment_sequential IS
    'Part of the primary key. Payment sequence within the order. It is not unique on its own, and it is not required to start at 1.';
COMMENT ON COLUMN gold.fact_payments.customer_id IS
    'Foreign key to dim_customer. Copied from the order so customer state can filter payment value.';
COMMENT ON COLUMN gold.fact_payments.purchase_date_key IS
    'Foreign key to dim_date. Copied from the order. This is the purchase-date role.';
COMMENT ON COLUMN gold.fact_payments.order_status IS
    'Foreign key to dim_order_status. Copied from the order. The fact still contains payments for every status.';
COMMENT ON COLUMN gold.fact_payments.payment_type IS
    'Foreign key to dim_payment_type. An order can have more than one type, so method order shares can add up to more than 100 percent.';
COMMENT ON COLUMN gold.fact_payments.payment_installments IS
    'Recorded installment count, from 0 through 24. Zero stays zero. This is not a cash-receipt date.';
COMMENT ON COLUMN gold.fact_payments.payment_value IS
    'Recorded payment amount in BRL. Zero stays zero. The sum of this column is Payment Value, including orders that were not delivered.';
COMMENT ON COLUMN gold.fact_payments.payment_row_count IS
    'Always 1, so a report can sum payment rows. Method usage counts distinct order_id rather than this column.';
COMMENT ON COLUMN gold.fact_payments.source_row_number IS
    'Source row number copied from silver.order_payments so the Gold row can be traced.';
COMMENT ON COLUMN gold.fact_payments.transformed_at_utc IS
    'Time when this Gold row was built.';

INSERT INTO gold.fact_payments (
    order_id,
    payment_sequential,
    customer_id,
    purchase_date_key,
    order_status,
    payment_type,
    payment_installments,
    payment_value,
    payment_row_count,
    source_row_number
)
SELECT
    payments.order_id,
    payments.payment_sequential,
    orders.customer_id,
    orders.purchase_date_key,
    orders.order_status,
    payments.payment_type,
    payments.payment_installments,
    payments.payment_value,
    1,
    payments.source_row_number
FROM silver.order_payments AS payments
JOIN gold.fact_orders AS orders
    ON orders.order_id = payments.order_id;

DO $fact_payments_checks$
DECLARE
    row_count BIGINT;
    distinct_orders BIGINT;
    silver_mismatch BIGINT;
    type_mismatch BIGINT;
    zero_values BIGINT;
    zero_installments BIGINT;
    zero_value_type_mismatch BIGINT;
    order_attribute_mismatch BIGINT;
    orders_without_payments BIGINT;
    multi_payment_orders BIGINT;
    value_mismatch BIGINT;
    key_mismatch BIGINT;
BEGIN
    SELECT COUNT(*), COUNT(DISTINCT order_id)
    INTO row_count, distinct_orders
    FROM gold.fact_payments;

    IF row_count <> 103886 OR distinct_orders <> 99440 THEN
        RAISE EXCEPTION
            'fact_payments key check failed: rows %, orders %',
            row_count,
            distinct_orders;
    END IF;

    SELECT COUNT(*)
    INTO silver_mismatch
    FROM gold.fact_payments AS facts
    FULL JOIN silver.order_payments AS payments
        ON payments.order_id = facts.order_id
        AND payments.payment_sequential = facts.payment_sequential
    WHERE facts.order_id IS NULL
        OR payments.order_id IS NULL
        OR facts.payment_type IS DISTINCT FROM payments.payment_type
        OR facts.payment_installments IS DISTINCT FROM payments.payment_installments
        OR facts.payment_value IS DISTINCT FROM payments.payment_value
        OR facts.source_row_number IS DISTINCT FROM payments.source_row_number;

    IF silver_mismatch <> 0 THEN
        RAISE EXCEPTION
            'fact_payments does not match silver.order_payments: %',
            silver_mismatch;
    END IF;

    SELECT COUNT(*)
    INTO type_mismatch
    FROM (
        SELECT payment_type, COUNT(*) AS type_rows
        FROM gold.fact_payments
        GROUP BY payment_type
    ) AS actual
    FULL OUTER JOIN (
        VALUES
            ('credit_card', 76795),
            ('boleto', 19784),
            ('voucher', 5775),
            ('debit_card', 1529),
            ('not_defined', 3)
    ) AS expected(payment_type, type_rows)
        ON expected.payment_type = actual.payment_type
        AND expected.type_rows = actual.type_rows
    WHERE expected.payment_type IS NULL
        OR actual.payment_type IS NULL;

    IF type_mismatch <> 0 THEN
        RAISE EXCEPTION 'fact_payments type counts do not match the profiled values';
    END IF;

    SELECT
        COUNT(*) FILTER (WHERE payment_value = 0),
        COUNT(*) FILTER (WHERE payment_installments = 0)
    INTO zero_values, zero_installments
    FROM gold.fact_payments;

    IF zero_values <> 9 OR zero_installments <> 2 THEN
        RAISE EXCEPTION
            'fact_payments zero check failed: zero value %, zero installments %',
            zero_values,
            zero_installments;
    END IF;

    SELECT COUNT(*)
    INTO zero_value_type_mismatch
    FROM gold.fact_payments
    WHERE (
            payment_installments = 0
            AND payment_type <> 'credit_card'
        )
        OR (
            payment_value = 0
            AND payment_type NOT IN ('voucher', 'not_defined')
        );

    IF zero_value_type_mismatch <> 0 THEN
        RAISE EXCEPTION
            'fact_payments zero rows are not the expected payment types: %',
            zero_value_type_mismatch;
    END IF;

    IF (
        SELECT COUNT(*)
        FROM gold.fact_payments
        WHERE payment_value = 0
            AND payment_type = 'voucher'
    ) <> 6
    OR (
        SELECT COUNT(*)
        FROM gold.fact_payments
        WHERE payment_value = 0
            AND payment_type = 'not_defined'
    ) <> 3 THEN
        RAISE EXCEPTION
            'fact_payments zero-value type split is not 6 voucher and 3 not_defined';
    END IF;

    SELECT COUNT(*)
    INTO order_attribute_mismatch
    FROM gold.fact_payments AS payments
    JOIN gold.fact_orders AS orders
        ON orders.order_id = payments.order_id
    WHERE payments.customer_id IS DISTINCT FROM orders.customer_id
        OR payments.purchase_date_key IS DISTINCT FROM orders.purchase_date_key
        OR payments.order_status IS DISTINCT FROM orders.order_status;

    IF order_attribute_mismatch <> 0 THEN
        RAISE EXCEPTION
            'fact_payments copied order attributes do not match fact_orders: %',
            order_attribute_mismatch;
    END IF;

    SELECT COUNT(*)
    INTO orders_without_payments
    FROM gold.fact_orders AS orders
    LEFT JOIN gold.fact_payments AS payments
        ON payments.order_id = orders.order_id
    WHERE payments.order_id IS NULL;

    IF orders_without_payments <> 1 THEN
        RAISE EXCEPTION
            'orders without payment rows check failed: %',
            orders_without_payments;
    END IF;

    SELECT COUNT(*)
    INTO multi_payment_orders
    FROM (
        SELECT order_id
        FROM gold.fact_payments
        GROUP BY order_id
        HAVING COUNT(*) > 1
    ) AS multi_payment;

    IF multi_payment_orders <> 2961 THEN
        RAISE EXCEPTION
            'multi-payment order check failed: %',
            multi_payment_orders;
    END IF;

    SELECT COUNT(*)
    INTO value_mismatch
    FROM (
        SELECT COALESCE(SUM(payment_value), 0) AS payment_value
        FROM gold.fact_payments
    ) AS gold_value
    CROSS JOIN (
        SELECT COALESCE(SUM(payment_value), 0) AS payment_value
        FROM silver.order_payments
    ) AS silver_value
    WHERE gold_value.payment_value IS DISTINCT FROM silver_value.payment_value;

    IF value_mismatch <> 0 THEN
        RAISE EXCEPTION 'payment value does not match Silver';
    END IF;

    SELECT COUNT(*)
    INTO key_mismatch
    FROM gold.fact_payments AS payments
    LEFT JOIN gold.dim_customer AS customers
        ON customers.customer_id = payments.customer_id
    LEFT JOIN gold.dim_date AS purchase_dates
        ON purchase_dates.date_key = payments.purchase_date_key
    LEFT JOIN gold.dim_order_status AS statuses
        ON statuses.order_status = payments.order_status
    LEFT JOIN gold.dim_payment_type AS payment_types
        ON payment_types.payment_type = payments.payment_type
    WHERE customers.customer_id IS NULL
        OR purchase_dates.date_key IS NULL
        OR statuses.order_status IS NULL
        OR payment_types.payment_type IS NULL;

    IF key_mismatch <> 0 THEN
        RAISE EXCEPTION
            'fact_payments dimension keys do not match the dimension rows: %',
            key_mismatch;
    END IF;
END
$fact_payments_checks$;

ALTER TABLE gold.fact_payments
    ADD CONSTRAINT fact_payments_customer_id_fkey
        FOREIGN KEY (customer_id) REFERENCES gold.dim_customer (customer_id),
    ADD CONSTRAINT fact_payments_purchase_date_key_fkey
        FOREIGN KEY (purchase_date_key) REFERENCES gold.dim_date (date_key),
    ADD CONSTRAINT fact_payments_order_status_fkey
        FOREIGN KEY (order_status) REFERENCES gold.dim_order_status (order_status),
    ADD CONSTRAINT fact_payments_payment_type_fkey
        FOREIGN KEY (payment_type) REFERENCES gold.dim_payment_type (payment_type);
