-- Build gold.dim_customer at the order-level customer grain.
-- Lifetime repeat attributes describe the person and are repeated on each
-- customer_id. Coordinates come only from the one-row-per-prefix table.
-- Silver is only read. A failed check rolls this whole build back.

CREATE TABLE gold.dim_customer (
    customer_id TEXT NOT NULL,
    customer_unique_id TEXT NOT NULL,
    customer_zip_code_prefix TEXT NOT NULL,
    customer_city TEXT NOT NULL,
    customer_state TEXT NOT NULL,
    lifetime_delivered_order_count INTEGER NOT NULL,
    is_lifetime_repeat_purchaser BOOLEAN NOT NULL,
    approximate_latitude NUMERIC NULL,
    approximate_longitude NUMERIC NULL,
    coordinate_status TEXT NULL,
    source_row_number BIGINT NOT NULL,
    transformed_at_utc TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT dim_customer_pkey PRIMARY KEY (customer_id),
    CONSTRAINT dim_customer_lifetime_count_nonnegative CHECK (
        lifetime_delivered_order_count >= 0
    ),
    CONSTRAINT dim_customer_repeat_matches_count CHECK (
        is_lifetime_repeat_purchaser = (lifetime_delivered_order_count >= 2)
    ),
    CONSTRAINT dim_customer_zip_prefix_length CHECK (
        char_length(customer_zip_code_prefix) = 5
    ),
    CONSTRAINT dim_customer_coordinate_status_known CHECK (
        coordinate_status IS NULL
        OR coordinate_status IN (
            'within_screening_bounds',
            'outside_screening_bounds'
        )
    ),
    CONSTRAINT dim_customer_coordinates_together CHECK (
        (
            approximate_latitude IS NULL
            AND approximate_longitude IS NULL
            AND coordinate_status IS NULL
        )
        OR (
            approximate_latitude IS NOT NULL
            AND approximate_longitude IS NOT NULL
            AND coordinate_status IS NOT NULL
        )
    )
);

COMMENT ON TABLE gold.dim_customer IS
    'One row per order-level customer_id. customer_unique_id is the person. Do not sum the lifetime columns; count distinct customer_unique_id.';

COMMENT ON COLUMN gold.dim_customer.customer_id IS
    'Primary key. In this extract one customer_id belongs to one order.';
COMMENT ON COLUMN gold.dim_customer.customer_unique_id IS
    'Person identifier across orders. Repeat-purchaser counts use this column, not customer_id.';
COMMENT ON COLUMN gold.dim_customer.customer_zip_code_prefix IS
    'Five-character ZIP prefix copied from Silver customers.';
COMMENT ON COLUMN gold.dim_customer.customer_city IS
    'Customer city copied from Silver. This is the city used in reports.';
COMMENT ON COLUMN gold.dim_customer.customer_state IS
    'Customer state copied from Silver. State concentration uses this column, not the geolocation state.';
COMMENT ON COLUMN gold.dim_customer.lifetime_delivered_order_count IS
    'Delivered orders for this customer_unique_id across the whole extract. The same number is repeated on every customer_id of that person and must not be summed.';
COMMENT ON COLUMN gold.dim_customer.is_lifetime_repeat_purchaser IS
    'True when the person has two or more delivered orders in this extract. A month filter still uses that full-history classification.';
COMMENT ON COLUMN gold.dim_customer.approximate_latitude IS
    'Approximate latitude from silver.geolocation_prefix. Null when the ZIP prefix has no prefix row. Not a precise address.';
COMMENT ON COLUMN gold.dim_customer.approximate_longitude IS
    'Approximate longitude from silver.geolocation_prefix. Null when the ZIP prefix has no prefix row. Not a precise address.';
COMMENT ON COLUMN gold.dim_customer.coordinate_status IS
    'within_screening_bounds or outside_screening_bounds from the prefix table. Null when the prefix is absent.';
COMMENT ON COLUMN gold.dim_customer.source_row_number IS
    'Source row number copied from silver.customers so the Gold row can be traced.';
COMMENT ON COLUMN gold.dim_customer.transformed_at_utc IS
    'Time when this Gold row was built.';

INSERT INTO gold.dim_customer (
    customer_id,
    customer_unique_id,
    customer_zip_code_prefix,
    customer_city,
    customer_state,
    lifetime_delivered_order_count,
    is_lifetime_repeat_purchaser,
    approximate_latitude,
    approximate_longitude,
    coordinate_status,
    source_row_number
)
SELECT
    customers.customer_id,
    customers.customer_unique_id,
    customers.customer_zip_code_prefix,
    customers.customer_city,
    customers.customer_state,
    person_orders.lifetime_delivered_order_count,
    person_orders.lifetime_delivered_order_count >= 2,
    prefixes.geolocation_lat,
    prefixes.geolocation_lng,
    prefixes.coordinate_status,
    customers.source_row_number
FROM silver.customers AS customers
JOIN (
    SELECT
        customers_for_person.customer_unique_id,
        COUNT(*) FILTER (WHERE orders.order_status = 'delivered')
            AS lifetime_delivered_order_count
    FROM silver.customers AS customers_for_person
    JOIN silver.orders AS orders
        ON orders.customer_id = customers_for_person.customer_id
    GROUP BY customers_for_person.customer_unique_id
) AS person_orders
    ON person_orders.customer_unique_id = customers.customer_unique_id
LEFT JOIN silver.geolocation_prefix AS prefixes
    ON prefixes.geolocation_zip_code_prefix = customers.customer_zip_code_prefix;

DO $dim_customer_checks$
DECLARE
    row_count BIGINT;
    distinct_customers BIGINT;
    distinct_people BIGINT;
    attribute_mismatch BIGINT;
    lifetime_mismatch BIGINT;
    missing_order_customers BIGINT;
    coordinate_mismatch BIGINT;
    missing_coordinates BIGINT;
BEGIN
    SELECT COUNT(*), COUNT(DISTINCT customer_id), COUNT(DISTINCT customer_unique_id)
    INTO row_count, distinct_customers, distinct_people
    FROM gold.dim_customer;

    IF row_count <> 99441
        OR distinct_customers <> 99441
        OR distinct_people <> 96096 THEN
        RAISE EXCEPTION
            'dim_customer key check failed: rows %, customer_id %, people %',
            row_count,
            distinct_customers,
            distinct_people;
    END IF;

    SELECT COUNT(*)
    INTO attribute_mismatch
    FROM gold.dim_customer AS gold_customers
    JOIN silver.customers AS silver_customers
        ON silver_customers.customer_id = gold_customers.customer_id
    WHERE gold_customers.customer_unique_id IS DISTINCT FROM silver_customers.customer_unique_id
        OR gold_customers.customer_zip_code_prefix IS DISTINCT FROM silver_customers.customer_zip_code_prefix
        OR gold_customers.customer_city IS DISTINCT FROM silver_customers.customer_city
        OR gold_customers.customer_state IS DISTINCT FROM silver_customers.customer_state
        OR gold_customers.source_row_number IS DISTINCT FROM silver_customers.source_row_number;

    IF attribute_mismatch <> 0 THEN
        RAISE EXCEPTION
            'dim_customer attributes do not match Silver: %',
            attribute_mismatch;
    END IF;

    SELECT COUNT(*)
    INTO lifetime_mismatch
    FROM gold.dim_customer AS gold_customers
    JOIN (
        SELECT
            customers.customer_unique_id,
            COUNT(*) FILTER (WHERE orders.order_status = 'delivered')
                AS lifetime_delivered_order_count
        FROM silver.customers AS customers
        JOIN silver.orders AS orders
            ON orders.customer_id = customers.customer_id
        GROUP BY customers.customer_unique_id
    ) AS expected
        ON expected.customer_unique_id = gold_customers.customer_unique_id
    WHERE gold_customers.lifetime_delivered_order_count
            IS DISTINCT FROM expected.lifetime_delivered_order_count
        OR gold_customers.is_lifetime_repeat_purchaser
            IS DISTINCT FROM (expected.lifetime_delivered_order_count >= 2);

    IF lifetime_mismatch <> 0 THEN
        RAISE EXCEPTION
            'dim_customer lifetime repeat attributes do not match delivered orders: %',
            lifetime_mismatch;
    END IF;

    SELECT COUNT(*)
    INTO missing_order_customers
    FROM silver.orders AS orders
    LEFT JOIN gold.dim_customer AS customers
        ON customers.customer_id = orders.customer_id
    WHERE customers.customer_id IS NULL;

    IF missing_order_customers <> 0 THEN
        RAISE EXCEPTION
            'orders without a Gold customer: %',
            missing_order_customers;
    END IF;

    SELECT COUNT(*)
    INTO coordinate_mismatch
    FROM gold.dim_customer AS customers
    LEFT JOIN silver.geolocation_prefix AS prefixes
        ON prefixes.geolocation_zip_code_prefix = customers.customer_zip_code_prefix
    WHERE customers.approximate_latitude IS DISTINCT FROM prefixes.geolocation_lat
        OR customers.approximate_longitude IS DISTINCT FROM prefixes.geolocation_lng
        OR customers.coordinate_status IS DISTINCT FROM prefixes.coordinate_status;

    IF coordinate_mismatch <> 0 THEN
        RAISE EXCEPTION
            'dim_customer coordinates do not match the prefix table: %',
            coordinate_mismatch;
    END IF;

    SELECT COUNT(*)
    INTO missing_coordinates
    FROM gold.dim_customer
    WHERE approximate_latitude IS NULL;

    IF missing_coordinates <> 278 THEN
        RAISE EXCEPTION
            'dim_customer missing-coordinate check failed: %',
            missing_coordinates;
    END IF;
END
$dim_customer_checks$;
