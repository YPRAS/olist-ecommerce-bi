-- Build silver.order_payments from bronze.olist_order_payments.
-- Payment value stays separate from merchandise price.
-- A failed check rolls this whole script back.

DROP TABLE IF EXISTS silver.order_payments;

CREATE TABLE silver.order_payments (
    order_id TEXT NOT NULL,
    payment_sequential INTEGER NOT NULL,
    payment_type TEXT NOT NULL,
    payment_installments INTEGER NOT NULL,
    payment_value NUMERIC(12, 2) NOT NULL,
    source_file_name TEXT NOT NULL,
    source_row_number BIGINT NOT NULL,
    transformed_at_utc TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT order_payments_pkey PRIMARY KEY (order_id, payment_sequential),
    CONSTRAINT order_payments_source_row_key UNIQUE (source_row_number),
    CONSTRAINT order_payments_type_known CHECK (
        payment_type IN (
            'boleto',
            'credit_card',
            'debit_card',
            'not_defined',
            'voucher'
        )
    ),
    CONSTRAINT order_payments_installments_range CHECK (
        payment_installments BETWEEN 0 AND 24
    ),
    CONSTRAINT order_payments_value_nonnegative CHECK (payment_value >= 0)
);

INSERT INTO silver.order_payments (
    order_id,
    payment_sequential,
    payment_type,
    payment_installments,
    payment_value,
    source_file_name,
    source_row_number
)
SELECT
    NULLIF(btrim(order_id), ''),
    NULLIF(btrim(payment_sequential), '')::INTEGER,
    NULLIF(btrim(payment_type), ''),
    NULLIF(btrim(payment_installments), '')::INTEGER,
    NULLIF(btrim(payment_value), '')::NUMERIC(12, 2),
    NULLIF(btrim(source_file_name), ''),
    source_row_number
FROM bronze.olist_order_payments;

DO $order_payments_checks$
DECLARE
    row_count BIGINT;
    order_count BIGINT;
    min_row BIGINT;
    max_row BIGINT;
    distinct_rows BIGINT;
    zero_installments BIGINT;
    zero_values BIGINT;
    type_mismatch BIGINT;
    missing_order BIGINT;
BEGIN
    SELECT COUNT(*), COUNT(DISTINCT order_id)
    INTO row_count, order_count
    FROM silver.order_payments;

    IF row_count <> 103886 OR order_count <> 99440 THEN
        RAISE EXCEPTION
            'payment grain check failed: rows %, orders %',
            row_count,
            order_count;
    END IF;

    SELECT
        COUNT(*) FILTER (WHERE payment_installments = 0),
        COUNT(*) FILTER (WHERE payment_value = 0)
    INTO zero_installments, zero_values
    FROM silver.order_payments;

    IF zero_installments <> 2 OR zero_values <> 9 THEN
        RAISE EXCEPTION
            'payment zero counts changed: installments %, values %',
            zero_installments,
            zero_values;
    END IF;

    SELECT COUNT(*)
    INTO type_mismatch
    FROM (
        SELECT payment_type, COUNT(*) AS type_rows
        FROM silver.order_payments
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
        RAISE EXCEPTION 'payment type counts do not match the profiled values';
    END IF;

    SELECT MIN(source_row_number), MAX(source_row_number), COUNT(DISTINCT source_row_number)
    INTO min_row, max_row, distinct_rows
    FROM silver.order_payments;

    IF min_row <> 1 OR max_row <> 103886 OR distinct_rows <> 103886 THEN
        RAISE EXCEPTION
            'payment source_row_number check failed: min %, max %, distinct %',
            min_row, max_row, distinct_rows;
    END IF;

    SELECT COUNT(*)
    INTO missing_order
    FROM silver.order_payments AS payments
    LEFT JOIN bronze.olist_orders AS orders
        ON NULLIF(btrim(orders.order_id), '') = payments.order_id
    WHERE orders.order_id IS NULL;

    IF missing_order <> 0 THEN
        RAISE EXCEPTION 'payments without an order: %', missing_order;
    END IF;
END
$order_payments_checks$;
