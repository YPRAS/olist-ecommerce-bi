-- Build gold.dim_payment_type from the five payment types kept in Silver.
-- not_defined stays its own member. A failed check rolls this build back.

CREATE TABLE gold.dim_payment_type (
    payment_type TEXT NOT NULL,
    payment_type_label TEXT NOT NULL,
    display_order SMALLINT NOT NULL,
    CONSTRAINT dim_payment_type_pkey PRIMARY KEY (payment_type),
    CONSTRAINT dim_payment_type_label_key UNIQUE (payment_type_label),
    CONSTRAINT dim_payment_type_display_order_key UNIQUE (display_order),
    CONSTRAINT dim_payment_type_display_order_range CHECK (
        display_order BETWEEN 1 AND 5
    )
);

COMMENT ON TABLE gold.dim_payment_type IS
    'One row per payment type. Conformed payment-method dimension for fact_payments. Amounts stay on the fact.';

COMMENT ON COLUMN gold.dim_payment_type.payment_type IS
    'Primary key. One of the five types preserved from Silver, including not_defined.';
COMMENT ON COLUMN gold.dim_payment_type.payment_type_label IS
    'Report label for the payment type.';
COMMENT ON COLUMN gold.dim_payment_type.display_order IS
    'Stable chart sort from credit card through not defined. Not a measure.';

INSERT INTO gold.dim_payment_type (
    payment_type,
    payment_type_label,
    display_order
)
VALUES
    ('credit_card', 'Credit card', 1),
    ('boleto', 'Boleto', 2),
    ('voucher', 'Voucher', 3),
    ('debit_card', 'Debit card', 4),
    ('not_defined', 'Not defined', 5);

DO $dim_payment_type_checks$
DECLARE
    row_count BIGINT;
    member_mismatch BIGINT;
    missing_silver_type BIGINT;
BEGIN
    SELECT COUNT(*)
    INTO row_count
    FROM gold.dim_payment_type;

    IF row_count <> 5 THEN
        RAISE EXCEPTION 'dim_payment_type row check failed: rows %', row_count;
    END IF;

    SELECT COUNT(*)
    INTO member_mismatch
    FROM gold.dim_payment_type AS actual
    FULL OUTER JOIN (
        VALUES
            ('credit_card', 'Credit card', 1::SMALLINT),
            ('boleto', 'Boleto', 2::SMALLINT),
            ('voucher', 'Voucher', 3::SMALLINT),
            ('debit_card', 'Debit card', 4::SMALLINT),
            ('not_defined', 'Not defined', 5::SMALLINT)
    ) AS expected(payment_type, payment_type_label, display_order)
        ON expected.payment_type = actual.payment_type
        AND expected.payment_type_label = actual.payment_type_label
        AND expected.display_order = actual.display_order
    WHERE expected.payment_type IS NULL
        OR actual.payment_type IS NULL;

    IF member_mismatch <> 0 THEN
        RAISE EXCEPTION 'dim_payment_type members do not match the rule sheet';
    END IF;

    SELECT COUNT(*)
    INTO missing_silver_type
    FROM (
        SELECT DISTINCT payment_type
        FROM silver.order_payments
    ) AS silver_types
    LEFT JOIN gold.dim_payment_type AS gold_types
        ON gold_types.payment_type = silver_types.payment_type
    WHERE gold_types.payment_type IS NULL;

    IF missing_silver_type <> 0 THEN
        RAISE EXCEPTION
            'Silver payment types missing from dim_payment_type: %',
            missing_silver_type;
    END IF;
END
$dim_payment_type_checks$;
