-- Drop the payment-side Gold tables before they are rebuilt.
-- The shared dimensions and the order and item facts stay in place.

DROP TABLE IF EXISTS gold.fact_payments;
DROP TABLE IF EXISTS gold.dim_payment_type;
