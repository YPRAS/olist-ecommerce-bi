-- Build gold.dim_order_status from the eight statuses kept in Silver.
-- Silver is only read. A failed check rolls this whole build back.

CREATE TABLE gold.dim_order_status (
    order_status TEXT NOT NULL,
    order_status_group TEXT NOT NULL,
    display_order SMALLINT NOT NULL,
    CONSTRAINT dim_order_status_pkey PRIMARY KEY (order_status),
    CONSTRAINT dim_order_status_display_order_key UNIQUE (display_order),
    CONSTRAINT dim_order_status_group_known CHECK (
        order_status_group IN (
            'delivered',
            'canceled',
            'unavailable',
            'in_progress'
        )
    ),
    CONSTRAINT dim_order_status_display_order_range CHECK (
        display_order BETWEEN 1 AND 8
    )
);

COMMENT ON TABLE gold.dim_order_status IS
    'One row per order status. Conformed status dimension for every Gold fact. Counts stay on the facts.';

COMMENT ON COLUMN gold.dim_order_status.order_status IS
    'Primary key. One of the eight statuses preserved from Silver.';
COMMENT ON COLUMN gold.dim_order_status.order_status_group IS
    'delivered, canceled, unavailable, or in_progress. Canceled and unavailable stay separate. in_progress means the extract had not reached a final status.';
COMMENT ON COLUMN gold.dim_order_status.display_order IS
    'Stable chart sort from delivered through unavailable. Not a measure.';

INSERT INTO gold.dim_order_status (
    order_status,
    order_status_group,
    display_order
)
VALUES
    ('delivered', 'delivered', 1),
    ('shipped', 'in_progress', 2),
    ('processing', 'in_progress', 3),
    ('invoiced', 'in_progress', 4),
    ('approved', 'in_progress', 5),
    ('created', 'in_progress', 6),
    ('canceled', 'canceled', 7),
    ('unavailable', 'unavailable', 8);

DO $dim_order_status_checks$
DECLARE
    row_count BIGINT;
    group_mismatch BIGINT;
    missing_silver_status BIGINT;
BEGIN
    SELECT COUNT(*)
    INTO row_count
    FROM gold.dim_order_status;

    IF row_count <> 8 THEN
        RAISE EXCEPTION 'dim_order_status row check failed: rows %', row_count;
    END IF;

    SELECT COUNT(*)
    INTO group_mismatch
    FROM gold.dim_order_status AS actual
    FULL OUTER JOIN (
        VALUES
            ('delivered', 'delivered', 1),
            ('shipped', 'in_progress', 2),
            ('processing', 'in_progress', 3),
            ('invoiced', 'in_progress', 4),
            ('approved', 'in_progress', 5),
            ('created', 'in_progress', 6),
            ('canceled', 'canceled', 7),
            ('unavailable', 'unavailable', 8)
    ) AS expected(order_status, order_status_group, display_order)
        ON expected.order_status = actual.order_status
        AND expected.order_status_group = actual.order_status_group
        AND expected.display_order = actual.display_order
    WHERE expected.order_status IS NULL
        OR actual.order_status IS NULL;

    IF group_mismatch <> 0 THEN
        RAISE EXCEPTION 'dim_order_status groups do not match the rule sheet';
    END IF;

    SELECT COUNT(*)
    INTO missing_silver_status
    FROM (
        SELECT DISTINCT order_status
        FROM silver.orders
    ) AS silver_status
    LEFT JOIN gold.dim_order_status AS gold_status
        ON gold_status.order_status = silver_status.order_status
    WHERE gold_status.order_status IS NULL;

    IF missing_silver_status <> 0 THEN
        RAISE EXCEPTION
            'Silver order statuses missing from dim_order_status: %',
            missing_silver_status;
    END IF;
END
$dim_order_status_checks$;
