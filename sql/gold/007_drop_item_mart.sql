-- Drop the item-side Gold tables before they are rebuilt.
-- The shared date, customer, and status dimensions stay in place.
-- fact_orders stays in place. This file does not drop it.

DROP TABLE IF EXISTS gold.fact_order_items;
DROP TABLE IF EXISTS gold.dim_seller;
DROP TABLE IF EXISTS gold.dim_product;
