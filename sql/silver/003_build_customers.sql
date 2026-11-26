-- Build silver.customers from bronze.olist_customers.
-- Bronze is only read. A failed check rolls this whole script back.

DROP TABLE IF EXISTS silver.customers;

CREATE TABLE silver.customers (
    customer_id TEXT NOT NULL,
    customer_unique_id TEXT NOT NULL,
    customer_zip_code_prefix TEXT NOT NULL,
    customer_city TEXT NOT NULL,
    customer_state TEXT NOT NULL,
    source_file_name TEXT NOT NULL,
    source_row_number BIGINT NOT NULL,
    transformed_at_utc TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT customers_pkey PRIMARY KEY (customer_id),
    CONSTRAINT customers_source_row_key UNIQUE (source_row_number),
    CONSTRAINT customers_zip_prefix_length CHECK (
        char_length(customer_zip_code_prefix) = 5
    ),
    CONSTRAINT customers_state_known CHECK (
        customer_state IN (
            'AC', 'AL', 'AM', 'AP', 'BA', 'CE', 'DF', 'ES', 'GO', 'MA',
            'MG', 'MS', 'MT', 'PA', 'PB', 'PE', 'PI', 'PR', 'RJ', 'RN',
            'RO', 'RR', 'RS', 'SC', 'SE', 'SP', 'TO'
        )
    )
);

INSERT INTO silver.customers (
    customer_id,
    customer_unique_id,
    customer_zip_code_prefix,
    customer_city,
    customer_state,
    source_file_name,
    source_row_number
)
SELECT
    NULLIF(btrim(customer_id), ''),
    NULLIF(btrim(customer_unique_id), ''),
    NULLIF(btrim(customer_zip_code_prefix), ''),
    NULLIF(btrim(customer_city), ''),
    NULLIF(btrim(customer_state), ''),
    NULLIF(btrim(source_file_name), ''),
    source_row_number
FROM bronze.olist_customers;

DO $customers_checks$
DECLARE
    row_count BIGINT;
    distinct_customers BIGINT;
    distinct_people BIGINT;
    min_row BIGINT;
    max_row BIGINT;
    distinct_rows BIGINT;
    orders_without_customer BIGINT;
    customers_without_one_order BIGINT;
    missing_geo_rows BIGINT;
    missing_geo_prefixes BIGINT;
BEGIN
    SELECT COUNT(*), COUNT(DISTINCT customer_id), COUNT(DISTINCT customer_unique_id)
    INTO row_count, distinct_customers, distinct_people
    FROM silver.customers;

    IF row_count <> 99441
        OR distinct_customers <> 99441
        OR distinct_people <> 96096 THEN
        RAISE EXCEPTION
            'customer key check failed: rows %, customer_id %, people %',
            row_count,
            distinct_customers,
            distinct_people;
    END IF;

    SELECT MIN(source_row_number), MAX(source_row_number), COUNT(DISTINCT source_row_number)
    INTO min_row, max_row, distinct_rows
    FROM silver.customers;

    IF min_row <> 1 OR max_row <> 99441 OR distinct_rows <> 99441 THEN
        RAISE EXCEPTION
            'customer source_row_number check failed: min %, max %, distinct %',
            min_row, max_row, distinct_rows;
    END IF;

    SELECT COUNT(*)
    INTO orders_without_customer
    FROM bronze.olist_orders AS orders
    LEFT JOIN silver.customers AS customers
        ON customers.customer_id = NULLIF(btrim(orders.customer_id), '')
    WHERE customers.customer_id IS NULL;

    SELECT COUNT(*)
    INTO customers_without_one_order
    FROM (
        SELECT customers.customer_id
        FROM silver.customers AS customers
        LEFT JOIN bronze.olist_orders AS orders
            ON NULLIF(btrim(orders.customer_id), '') = customers.customer_id
        GROUP BY customers.customer_id
        HAVING COUNT(orders.customer_id) <> 1
    ) AS mismatched;

    IF orders_without_customer <> 0 OR customers_without_one_order <> 0 THEN
        RAISE EXCEPTION
            'customer-order match failed: orders without customer %, customers without one order %',
            orders_without_customer,
            customers_without_one_order;
    END IF;

    WITH geolocation_prefixes AS (
        SELECT DISTINCT btrim(geolocation_zip_code_prefix) AS zip_prefix
        FROM bronze.olist_geolocation
    )
    SELECT COUNT(*), COUNT(DISTINCT customers.customer_zip_code_prefix)
    INTO missing_geo_rows, missing_geo_prefixes
    FROM silver.customers AS customers
    LEFT JOIN geolocation_prefixes
        ON geolocation_prefixes.zip_prefix = customers.customer_zip_code_prefix
    WHERE geolocation_prefixes.zip_prefix IS NULL;

    IF missing_geo_rows <> 278 OR missing_geo_prefixes <> 157 THEN
        RAISE EXCEPTION
            'customer geolocation gap changed: rows %, prefixes %',
            missing_geo_rows,
            missing_geo_prefixes;
    END IF;
END
$customers_checks$;
