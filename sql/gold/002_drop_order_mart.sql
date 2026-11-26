-- Drop the order-side Gold tables before they are rebuilt.
-- The item and payment facts also reference the shared dimensions, so they
-- are dropped here and must be rebuilt after this order build.
-- Product, seller, and payment-type dimensions do not reference these tables
-- and are left in place.

DROP TABLE IF EXISTS gold.fact_payments;
DROP TABLE IF EXISTS gold.fact_order_items;
DROP TABLE IF EXISTS gold.fact_orders;
DROP TABLE IF EXISTS gold.dim_customer;
DROP TABLE IF EXISTS gold.dim_order_status;
DROP TABLE IF EXISTS gold.dim_date;
