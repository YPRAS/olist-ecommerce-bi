-- Build gold.dim_date from the order dates that this fact uses.
-- Silver is only read. A failed check rolls this whole build back.

CREATE TABLE gold.dim_date (
    date_key INTEGER NOT NULL,
    full_date DATE NOT NULL,
    calendar_year INTEGER NOT NULL,
    calendar_quarter INTEGER NOT NULL,
    month_number INTEGER NOT NULL,
    month_name TEXT NOT NULL,
    year_month TEXT NOT NULL,
    year_month_number INTEGER NOT NULL,
    CONSTRAINT dim_date_pkey PRIMARY KEY (date_key),
    CONSTRAINT dim_date_full_date_key UNIQUE (full_date),
    CONSTRAINT dim_date_quarter_range CHECK (calendar_quarter BETWEEN 1 AND 4),
    CONSTRAINT dim_date_month_range CHECK (month_number BETWEEN 1 AND 12),
    CONSTRAINT dim_date_month_name_known CHECK (
        month_name IN (
            'January', 'February', 'March', 'April', 'May', 'June',
            'July', 'August', 'September', 'October', 'November', 'December'
        )
    )
);

COMMENT ON TABLE gold.dim_date IS
    'One row per calendar day. Shared date dimension for Gold facts. The active role is the purchase date.';

COMMENT ON COLUMN gold.dim_date.date_key IS
    'Surrogate key in YYYYMMDD form. Facts store this integer, not a separate date key per role.';
COMMENT ON COLUMN gold.dim_date.full_date IS
    'The calendar day this row describes.';
COMMENT ON COLUMN gold.dim_date.calendar_year IS
    'Calendar year of full_date. The report uses the calendar year, not a fiscal year.';
COMMENT ON COLUMN gold.dim_date.calendar_quarter IS
    'Calendar quarter of full_date, from 1 through 4.';
COMMENT ON COLUMN gold.dim_date.month_number IS
    'Month number of full_date, from 1 through 12.';
COMMENT ON COLUMN gold.dim_date.month_name IS
    'English month name. It is fixed in the build so a database locale cannot rename it.';
COMMENT ON COLUMN gold.dim_date.year_month IS
    'Calendar month as YYYY-MM, the label for a monthly chart.';
COMMENT ON COLUMN gold.dim_date.year_month_number IS
    'Calendar month as YYYYMM. Use this to sort year_month.';

WITH date_bounds AS (
    SELECT
        LEAST(
            MIN(order_purchase_timestamp::DATE),
            MIN(order_estimated_delivery_date),
            MIN(order_delivered_customer_date::DATE)
        ) AS start_date,
        GREATEST(
            MAX(order_purchase_timestamp::DATE),
            MAX(order_estimated_delivery_date),
            MAX(order_delivered_customer_date::DATE)
        ) AS end_date
    FROM silver.orders
),
calendar_days AS (
    SELECT generate_series(
        start_date::TIMESTAMP,
        end_date::TIMESTAMP,
        INTERVAL '1 day'
    )::DATE AS full_date
    FROM date_bounds
)
INSERT INTO gold.dim_date (
    date_key,
    full_date,
    calendar_year,
    calendar_quarter,
    month_number,
    month_name,
    year_month,
    year_month_number
)
SELECT
    TO_CHAR(full_date, 'YYYYMMDD')::INTEGER,
    full_date,
    EXTRACT(YEAR FROM full_date)::INTEGER,
    EXTRACT(QUARTER FROM full_date)::INTEGER,
    EXTRACT(MONTH FROM full_date)::INTEGER,
    CASE EXTRACT(MONTH FROM full_date)::INTEGER
        WHEN 1 THEN 'January'
        WHEN 2 THEN 'February'
        WHEN 3 THEN 'March'
        WHEN 4 THEN 'April'
        WHEN 5 THEN 'May'
        WHEN 6 THEN 'June'
        WHEN 7 THEN 'July'
        WHEN 8 THEN 'August'
        WHEN 9 THEN 'September'
        WHEN 10 THEN 'October'
        WHEN 11 THEN 'November'
        WHEN 12 THEN 'December'
    END,
    TO_CHAR(full_date, 'YYYY-MM'),
    TO_CHAR(full_date, 'YYYYMM')::INTEGER
FROM calendar_days;

DO $dim_date_checks$
DECLARE
    row_count BIGINT;
    expected_days BIGINT;
    key_mismatch BIGINT;
    part_mismatch BIGINT;
    missing_order_dates BIGINT;
BEGIN
    SELECT COUNT(*)
    INTO row_count
    FROM gold.dim_date;

    SELECT (MAX(full_date) - MIN(full_date) + 1)
    INTO expected_days
    FROM gold.dim_date;

    IF row_count <> expected_days THEN
        RAISE EXCEPTION
            'dim_date has a gap: rows %, days from start through end %',
            row_count,
            expected_days;
    END IF;

    SELECT COUNT(*)
    INTO key_mismatch
    FROM gold.dim_date
    WHERE date_key <> TO_CHAR(full_date, 'YYYYMMDD')::INTEGER
        OR year_month <> TO_CHAR(full_date, 'YYYY-MM')
        OR year_month_number <> TO_CHAR(full_date, 'YYYYMM')::INTEGER;

    IF key_mismatch <> 0 THEN
        RAISE EXCEPTION 'dim_date keys do not match full_date: %', key_mismatch;
    END IF;

    SELECT COUNT(*)
    INTO part_mismatch
    FROM gold.dim_date
    WHERE calendar_year <> EXTRACT(YEAR FROM full_date)::INTEGER
        OR calendar_quarter <> EXTRACT(QUARTER FROM full_date)::INTEGER
        OR month_number <> EXTRACT(MONTH FROM full_date)::INTEGER;

    IF part_mismatch <> 0 THEN
        RAISE EXCEPTION 'dim_date calendar parts do not match full_date: %', part_mismatch;
    END IF;

    SELECT COUNT(*)
    INTO missing_order_dates
    FROM (
        SELECT order_purchase_timestamp::DATE AS full_date
        FROM silver.orders
        UNION
        SELECT order_estimated_delivery_date
        FROM silver.orders
        UNION
        SELECT order_delivered_customer_date::DATE
        FROM silver.orders
        WHERE order_delivered_customer_date IS NOT NULL
    ) AS used_dates
    LEFT JOIN gold.dim_date AS dates
        ON dates.full_date = used_dates.full_date
    WHERE dates.full_date IS NULL;

    IF missing_order_dates <> 0 THEN
        RAISE EXCEPTION
            'order dates are missing from dim_date: %',
            missing_order_dates;
    END IF;
END
$dim_date_checks$;
