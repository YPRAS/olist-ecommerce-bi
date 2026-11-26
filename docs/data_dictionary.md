# Olist Source Data Dictionary

## 1. Purpose

This dictionary consolidates publisher documentation with evidence from the
downloaded Olist CSV files. It records each source table's grain, validated key,
column meaning, semantic type, observed blanks, and relationship role.

The semantic types describe business meaning before PostgreSQL physical types
are selected. Bronze must preserve source values and exact source column names.

Profiling command:

```powershell
python .\scripts\data_profile\profile_all_sources.py
```

Profile date: 2026-11-10

## 2. Customers

Source: `olist_customers_dataset.csv`

- Observed rows: 99,441
- Grain: one order-level customer record per `customer_id`
- Validated key: `customer_id`
- Relationship: one customer row matches exactly one order row in this extract
- Person-level identifier: `customer_unique_id`

Columns:

- `customer_id` — Identifier text; 0 blanks; validated primary-key candidate.
  Order-level customer identifier referenced by orders.
- `customer_unique_id` — Identifier text; 0 blanks. Cross-order customer
  identifier used for repeat-purchaser analysis. There are 96,096 distinct
  values; 2,997 occur in multiple customer rows.
- `customer_zip_code_prefix` — Postal-prefix text; 0 blanks. First five digits of
  the customer's ZIP code. Treat as text to preserve leading zeros.
- `customer_city` — Text; 0 blanks. Customer city name.
- `customer_state` — Short text; 0 blanks. Customer state code.

Quality notes:

- `customer_id` must not be used as a person-level repeat-customer key.
- 278 customer rows use 157 ZIP prefixes absent from geolocation.

## 3. Geolocation

Source: `olist_geolocation_dataset.csv`

- Observed rows: 1,000,163
- Grain: one geographic observation associated with a ZIP-code prefix
- Validated key: none at raw source grain
- Distinct ZIP prefixes: 19,015
- ZIP prefixes with multiple rows: 17,972
- Maximum rows for one ZIP prefix: 1,146

Columns:

- `geolocation_zip_code_prefix` — Postal-prefix text; 0 blanks. First five
  digits of a Brazilian ZIP code.
- `geolocation_lat` — Decimal coordinate; 0 blanks and 0 parse failures.
  Observed range: -36.6053744107061 to 45.06593318269697.
- `geolocation_lng` — Decimal coordinate; 0 blanks and 0 parse failures.
  Observed range: -101.46676644931476 to 121.10539381057764.
- `geolocation_city` — Text; 0 blanks. City name associated with the observation.
- `geolocation_state` — Short text; 0 blanks. State code associated with the
  observation.

Quality notes:

- Raw ZIP prefixes are not unique and cannot safely act as a dimension key.
- Direct joins to raw geolocation can multiply customers, sellers, orders, and
  analytical measures.
- Twenty-nine latitude rows and 26 longitude rows fall outside the broad Brazil
  bounds used by the profiler. Bounds are screening rules, not corrections.
- A documented Silver rule must select or derive one representative geography
  per ZIP prefix before analytical use.

## 4. Orders

Source: `olist_orders_dataset.csv`

- Observed rows: 99,441
- Grain: one row per order
- Validated key: `order_id`
- Validated foreign key: `customer_id` to customers

Columns:

- `order_id` — Identifier text; 0 blanks; validated primary-key candidate.
- `customer_id` — Identifier text; 0 blanks and 0 orphans. References customers.
- `order_status` — Categorical text; 0 blanks. Eight observed lifecycle statuses:
  approved, canceled, created, delivered, invoiced, processing, shipped, and
  unavailable.
- `order_purchase_timestamp` — Timestamp; 0 blanks and 0 parse failures.
  Observed range: 2016-09-04 21:15:19 to 2018-10-17 17:30:18.
- `order_approved_at` — Timestamp; 160 blanks and 0 parse failures when present.
- `order_delivered_carrier_date` — Timestamp; 1,783 blanks and 0 parse failures
  when present. Represents handoff to the logistics carrier.
- `order_delivered_customer_date` — Timestamp; 2,965 blanks and 0 parse failures
  when present. Represents delivery to the customer.
- `order_estimated_delivery_date` — Timestamp; 0 blanks and 0 parse failures.
  Delivery estimate communicated to the customer.

Quality notes:

- Timestamp nullability depends partly on order lifecycle status.
- Lifecycle sequence rules still require explicit validation and documentation.
- There are 775 orders without item rows and one order without a payment row.

## 5. Order Items

Source: `olist_order_items_dataset.csv`

- Observed rows: 112,650
- Grain: one item sequence within an order
- Validated composite key: (`order_id`, `order_item_id`)
- Validated foreign keys: `order_id`, `product_id`, and `seller_id`
- Orders represented: 98,666
- Orders with multiple item rows: 9,803
- Maximum item rows in one order: 21

Columns:

- `order_id` — Identifier text; 0 blanks and 0 orphans. References orders.
- `order_item_id` — Integer sequence; 0 blanks. Sequential item number within
  the order; unique only together with `order_id`.
- `product_id` — Identifier text; 0 blanks and 0 orphans. References products.
- `seller_id` — Identifier text; 0 blanks and 0 orphans. References sellers.
- `shipping_limit_date` — Timestamp; 0 blanks and 0 parse failures. Seller
  deadline for handing the item to the logistics partner. The maximum observed
  timestamp is in 2020 and requires review.
- `price` — Decimal currency value; 0 blanks, invalids, negatives, or zeros.
  Observed range: BRL 0.85 to BRL 6,735.00.
- `freight_value` — Decimal currency value; 0 blanks, invalids, or negatives.
  There are 383 zero values. Observed range: BRL 0.00 to BRL 409.68.

Quality notes:

- Item price and freight belong at item grain and must be summed before
  order-level analysis.
- 1,278 orders involve multiple sellers; the maximum is five sellers.
- Joining items directly to payments or reviews can produce fan-out.

## 6. Order Payments

Source: `olist_order_payments_dataset.csv`

- Observed rows: 103,886
- Grain: one payment sequence within an order
- Validated composite key: (`order_id`, `payment_sequential`)
- Validated foreign key: `order_id` to orders
- Orders represented: 99,440
- Orders with multiple payment rows: 2,961
- Maximum payment rows for one order: 29

Columns:

- `order_id` — Identifier text; 0 blanks and 0 orphans. References orders.
- `payment_sequential` — Integer sequence; 0 blanks. Identifies a payment row
  within an order.
- `payment_type` — Categorical text; 0 blanks. Observed values are boleto,
  credit_card, debit_card, not_defined, and voucher.
- `payment_installments` — Integer count; 0 blanks or parse failures. Observed
  range: 0 to 24; two rows contain zero and require review.
- `payment_value` — Decimal currency value; 0 blanks, parse failures, or
  negatives. Nine rows contain zero. Observed range: BRL 0.00 to BRL 13,664.08.

Quality notes:

- Payment value is not interchangeable with merchandise price or accounting revenue.
- Multiple payment rows per order make direct item-to-payment joins unsafe.

## 7. Order Reviews

Source: `olist_order_reviews_dataset.csv`

- Observed rows: 99,224
- Grain: one observed (`review_id`, `order_id`) review record
- Validated composite key: (`review_id`, `order_id`)
- Validated foreign key: `order_id` to orders
- Distinct reviewed orders: 98,673
- Orders with multiple review rows: 547
- Maximum review rows for one order: 3

Columns:

- `review_id` — Identifier text; 0 blanks. Not independently unique: 789 values
  repeat.
- `order_id` — Identifier text; 0 blanks and 0 orphans. Not independently unique:
  547 values repeat.
- `review_score` — Integer score; 0 blanks or parse failures. Valid observed range:
  1 to 5.
- `review_comment_title` — Free text in Portuguese; 87,658 blanks.
- `review_comment_message` — Free text in Portuguese; 58,274 blanks.
- `review_creation_date` — Timestamp; 0 blanks or parse failures. Date when the
  survey was sent.
- `review_answer_timestamp` — Timestamp; 0 blanks or parse failures. Timestamp
  when the survey was answered.

Quality notes:

- Review reporting needs a documented canonical one-review-per-order rule.
- Review text is optional and anonymized.
- Joining reviews directly to items can duplicate item measures.

## 8. Products

Source: `olist_products_dataset.csv`

- Observed rows: 32,951
- Grain: one row per product
- Validated key: `product_id`
- Optional relationship: `product_category_name` to category translation

Columns:

- `product_id` — Identifier text; 0 blanks; validated primary-key candidate.
- `product_category_name` — Categorical text in Portuguese; 610 blanks.
  Thirteen product rows use two nonblank category names absent from translation.
- `product_name_lenght` — Integer count; 610 blanks. Character count extracted
  from the product name. Source spelling is intentionally preserved.
- `product_description_lenght` — Integer count; 610 blanks. Character count
  extracted from the product description.
- `product_photos_qty` — Integer count; 610 blanks. Number of published photos.
- `product_weight_g` — Numeric measure in grams; 2 blanks and 4 zeros.
- `product_length_cm` — Numeric measure in centimeters; 2 blanks.
- `product_height_cm` — Numeric measure in centimeters; 2 blanks.
- `product_width_cm` — Numeric measure in centimeters; 2 blanks.

Quality notes:

- Bronze must retain the misspelled `lenght` source names.
- Silver may standardize names only with documented mappings.
- Missing and untranslated categories must remain visible as unknown/unmapped,
  rather than being silently dropped.

## 9. Sellers

Source: `olist_sellers_dataset.csv`

- Observed rows: 3,095
- Grain: one row per seller
- Validated key: `seller_id`

Columns:

- `seller_id` — Identifier text; 0 blanks; validated primary-key candidate.
- `seller_zip_code_prefix` — Postal-prefix text; 0 blanks. First five digits of
  the seller's ZIP code.
- `seller_city` — Text; 0 blanks. Seller city name.
- `seller_state` — Short text; 0 blanks. Seller state code.

Quality notes:

- Seven seller ZIP prefixes are absent from geolocation.
- The source provides no dedicated seller-rating field.

## 10. Product Category Translation

Source: `product_category_name_translation.csv`

- Observed rows: 71
- Grain: one row per Portuguese category name
- Validated key: `product_category_name`

Columns:

- `product_category_name` — Categorical text; 0 blanks; validated primary-key
  candidate. Portuguese product-category name.
- `product_category_name_english` — Categorical text; 0 blanks. English
  translation of the category.

Quality notes:

- All 71 translation keys are referenced by products.
- Products contain two additional nonblank category names without translations.

## 11. Validated Relationship Summary

- Customers to orders: observed one-to-one through `customer_id`.
- Orders to order items: one-to-zero-or-many through `order_id`.
- Products to order items: one-to-zero-or-many through `product_id`.
- Sellers to order items: one-to-zero-or-many through `seller_id`.
- Orders to payments: one-to-zero-or-many through `order_id`.
- Orders to reviews: one-to-zero-or-many through `order_id`.
- Category translation to products: optional one-to-many category lookup; some
  product categories are blank or unmatched.
- Geolocation to customers and sellers: raw many-to-many prefix match, not a safe
  referential relationship.

## 12. ER and Modelling Consequences

- Preserve each source table separately in Bronze.
- Do not flatten item, payment, and review data into one raw table.
- Do not enforce product-category translation or geolocation matches as mandatory
  Bronze foreign keys because unmatched source values exist.
- Model geolocation only after defining a one-row-per-prefix Silver rule.
- Canonicalize reviews before order-level review KPIs.
- Define Gold fact-table grain independently from this source relational model.
