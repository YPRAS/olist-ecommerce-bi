-- Build silver.orders from bronze.olist_orders.
-- Bronze is only read. A failed check rolls this whole script back.

DROP TABLE IF EXISTS silver.orders;

CREATE TABLE silver.orders (
    order_id TEXT NOT NULL,
    customer_id TEXT NOT NULL,
    order_status TEXT NOT NULL,
    order_purchase_timestamp TIMESTAMP WITHOUT TIME ZONE NOT NULL,
    order_approved_at TIMESTAMP WITHOUT TIME ZONE NULL,
    order_delivered_carrier_date TIMESTAMP WITHOUT TIME ZONE NULL,
    order_delivered_customer_date TIMESTAMP WITHOUT TIME ZONE NULL,
    order_estimated_delivery_date DATE NOT NULL,
    source_file_name TEXT NOT NULL,
    source_row_number BIGINT NOT NULL,
    transformed_at_utc TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT orders_pkey PRIMARY KEY (order_id),
    CONSTRAINT orders_source_row_key UNIQUE (source_row_number),
    CONSTRAINT orders_status_known CHECK (
        order_status IN (
            'approved',
            'canceled',
            'created',
            'delivered',
            'invoiced',
            'processing',
            'shipped',
            'unavailable'
        )
    )
);

INSERT INTO silver.orders (
    order_id,
    customer_id,
    order_status,
    order_purchase_timestamp,
    order_approved_at,
    order_delivered_carrier_date,
    order_delivered_customer_date,
    order_estimated_delivery_date,
    source_file_name,
    source_row_number
)
SELECT
    NULLIF(btrim(order_id), ''),
    NULLIF(btrim(customer_id), ''),
    lower(NULLIF(btrim(order_status), '')),
    NULLIF(btrim(order_purchase_timestamp), '')::TIMESTAMP WITHOUT TIME ZONE,
    NULLIF(btrim(order_approved_at), '')::TIMESTAMP WITHOUT TIME ZONE,
    NULLIF(btrim(order_delivered_carrier_date), '')::TIMESTAMP WITHOUT TIME ZONE,
    NULLIF(btrim(order_delivered_customer_date), '')::TIMESTAMP WITHOUT TIME ZONE,
    NULLIF(btrim(order_estimated_delivery_date), '')::DATE,
    NULLIF(btrim(source_file_name), ''),
    source_row_number
FROM bronze.olist_orders;

DO $orders_checks$
DECLARE
    row_count BIGINT;
    distinct_orders BIGINT;
    null_required BIGINT;
    orphan_customers BIGINT;
    approved_nulls BIGINT;
    carrier_nulls BIGINT;
    customer_nulls BIGINT;
    min_row BIGINT;
    max_row BIGINT;
    distinct_rows BIGINT;
    status_mismatch BIGINT;
BEGIN
    SELECT COUNT(*), COUNT(DISTINCT order_id)
    INTO row_count, distinct_orders
    FROM silver.orders;

    IF row_count <> 99441 OR distinct_orders <> 99441 THEN
        RAISE EXCEPTION
            'order key check failed: rows %, distinct order_id %',
            row_count,
            distinct_orders;
    END IF;

    SELECT COUNT(*)
    INTO null_required
    FROM silver.orders
    WHERE customer_id IS NULL
        OR order_status IS NULL
        OR order_purchase_timestamp IS NULL
        OR order_estimated_delivery_date IS NULL;

    IF null_required <> 0 THEN
        RAISE EXCEPTION 'required order values are null: %', null_required;
    END IF;

    SELECT COUNT(*)
    INTO orphan_customers
    FROM silver.orders AS orders
    LEFT JOIN bronze.olist_customers AS customers
        ON customers.customer_id = orders.customer_id
    WHERE customers.customer_id IS NULL;

    IF orphan_customers <> 0 THEN
        RAISE EXCEPTION 'orders without a Bronze customer: %', orphan_customers;
    END IF;

    SELECT
        COUNT(*) FILTER (WHERE order_approved_at IS NULL),
        COUNT(*) FILTER (WHERE order_delivered_carrier_date IS NULL),
        COUNT(*) FILTER (WHERE order_delivered_customer_date IS NULL)
    INTO approved_nulls, carrier_nulls, customer_nulls
    FROM silver.orders;

    IF approved_nulls <> 160
        OR carrier_nulls <> 1783
        OR customer_nulls <> 2965 THEN
        RAISE EXCEPTION
            'timestamp null counts failed: approved %, carrier %, customer %',
            approved_nulls,
            carrier_nulls,
            customer_nulls;
    END IF;

    SELECT
        MIN(source_row_number),
        MAX(source_row_number),
        COUNT(DISTINCT source_row_number)
    INTO min_row, max_row, distinct_rows
    FROM silver.orders;

    IF min_row <> 1 OR max_row <> 99441 OR distinct_rows <> 99441 THEN
        RAISE EXCEPTION
            'source_row_number check failed: min %, max %, distinct %',
            min_row,
            max_row,
            distinct_rows;
    END IF;

    SELECT COUNT(*)
    INTO status_mismatch
    FROM (
        SELECT order_status, COUNT(*) AS status_rows
        FROM silver.orders
        GROUP BY order_status
    ) AS actual
    FULL OUTER JOIN (
        VALUES
            ('approved', 2),
            ('canceled', 625),
            ('created', 5),
            ('delivered', 96478),
            ('invoiced', 314),
            ('processing', 301),
            ('shipped', 1107),
            ('unavailable', 609)
    ) AS expected(order_status, status_rows)
        ON expected.order_status = actual.order_status
        AND expected.status_rows = actual.status_rows
    WHERE expected.order_status IS NULL
        OR actual.order_status IS NULL;

    IF status_mismatch <> 0 THEN
        RAISE EXCEPTION 'order status counts do not match the profiled values';
    END IF;
END
$orders_checks$;
