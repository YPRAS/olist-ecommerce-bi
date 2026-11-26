# Gold Schema

Gold is the star schema Power BI imports. It is built from Silver. A Gold build does not change Silver or Bronze.

There are three facts because an order, an order item, and a payment are three grains. The facts are not related to each other. A report reaches shared context through dimensions. Merchandise price and freight stay on `fact_order_items`. Payment value stays on `fact_payments`. `fact_orders` stores order counts, status, delivery, repeat sequence, and the canonical review score.

## Star

```mermaid
erDiagram
    dim_date ||--o{ fact_orders : "purchase_date_key"
    dim_customer ||--o{ fact_orders : "customer_id"
    dim_order_status ||--o{ fact_orders : "order_status"
    dim_date ||--o{ fact_order_items : "purchase_date_key"
    dim_customer ||--o{ fact_order_items : "customer_id"
    dim_order_status ||--o{ fact_order_items : "order_status"
    dim_product ||--o{ fact_order_items : "product_id"
    dim_seller ||--o{ fact_order_items : "seller_id"
    dim_date ||--o{ fact_payments : "purchase_date_key"
    dim_customer ||--o{ fact_payments : "customer_id"
    dim_order_status ||--o{ fact_payments : "order_status"
    dim_payment_type ||--o{ fact_payments : "payment_type"

    fact_orders {
        text order_id PK
        int purchase_date_key FK
        int delivered_customer_date_key FK
        text customer_id FK
        text order_status FK
        int review_score
        int delivered_purchase_sequence
    }
    fact_order_items {
        text order_id PK
        int order_item_id PK
        text product_id FK
        text seller_id FK
        numeric price
        numeric freight_value
    }
    fact_payments {
        text order_id PK
        int payment_sequential PK
        text payment_type FK
        numeric payment_value
    }
    dim_date {
        int date_key PK
        date full_date
        int calendar_year
        text year_month
    }
    dim_customer {
        text customer_id PK
        text customer_unique_id
        text customer_state
        boolean is_lifetime_repeat_purchaser
    }
    dim_order_status {
        text order_status PK
        text order_status_group
    }
    dim_product {
        text product_id PK
        text product_category_name_english
    }
    dim_seller {
        text seller_id PK
        text seller_state
    }
    dim_payment_type {
        text payment_type PK
        text payment_type_label
    }
```

`fact_orders.delivered_customer_date_key` is a second relationship to `dim_date`. In Power BI the purchase-date relationship is active. The delivery-date relationship stays inactive. Item and payment facts carry purchase date only.

Each item and payment row copies `customer_id`, purchase date, and `order_status` from the order at build time. Copied delivery and review flags on `fact_order_items` repeat on every item of the order. A seller or category rate counts distinct `order_id`. It does not sum those flags.

## Grain

| Table | One row is | Measures it owns | SQL |
|---|---|---|---|
| `gold.fact_orders` | one `order_id` | order counts, status flags, delivery, repeat sequence, canonical review score | `sql/gold/006_build_fact_orders.sql` |
| `gold.fact_order_items` | one `(order_id, order_item_id)` | `price`, `freight_value`, units | `sql/gold/010_build_fact_order_items.sql` |
| `gold.fact_payments` | one `(order_id, payment_sequential)` | `payment_value`, installments | `sql/gold/013_build_fact_payments.sql` |
| `gold.dim_date` | one calendar day | none | `sql/gold/003_build_dim_date.sql` |
| `gold.dim_customer` | one `customer_id` | none. `customer_unique_id` is the person | `sql/gold/005_build_dim_customer.sql` |
| `gold.dim_order_status` | one of the eight statuses | none | `sql/gold/004_build_dim_order_status.sql` |
| `gold.dim_product` | one `product_id` | none | `sql/gold/008_build_dim_product.sql` |
| `gold.dim_seller` | one `seller_id` | none | `sql/gold/009_build_dim_seller.sql` |
| `gold.dim_payment_type` | one of the five payment types | none | `sql/gold/012_build_dim_payment_type.sql` |

`dim_customer` stays at `customer_id`. In this extract that key is one row per order. Collapsing the dimension to the person would mix locations when the same person ordered from more than one place. Lifetime repeat attributes describe the person and are repeated on every `customer_id` of that person. They are filter attributes. Summing the flag would count order-level customer rows.

`dim_date.date_key` is an integer `YYYYMMDD`. The other dimensions keep the natural keys already checked in Silver. This extract has no effective dates for a customer or seller attribute change, so the rebuild replaces each Gold table. That is Type 1 history for a closed file.

## Status, delivery, and review columns

`dim_order_status.order_status_group` maps the eight statuses:

| Group | Statuses |
|---|---|
| `delivered` | `delivered` |
| `canceled` | `canceled` |
| `unavailable` | `unavailable` |
| `in_progress` | `created`, `approved`, `invoiced`, `processing`, `shipped` |

`in_progress` means the extract ended on 17 October 2018 before the order reached a final status.

An order is delivery-eligible when its status is `delivered` and `order_delivered_customer_date` is present. Eight delivered orders have no customer delivery timestamp. They remain delivered orders, and they are excluded from on-time and late rates.

On-time and late compare calendar dates. The estimate is a date. A delivery later on that same calendar day counts as on time. `delivery_days` is the customer delivery timestamp minus the purchase timestamp, in decimal days. A negative duration is stored as null and left out of the average. `delay_days` is stored only for late orders.

`review_score` on `fact_orders` comes from the one Silver review row where `is_canonical` is true. An order with no review keeps a null score.

## Build order

```powershell
python .\scripts\gold\build_gold_orders.py
python .\scripts\gold\build_gold_order_items.py
python .\scripts\gold\build_gold_payments.py
```

The order build drops `fact_order_items` and `fact_payments` because those tables reference the shared dimensions. Run the item build and the payment build again after an order rebuild.

Checked sizes after a full Gold run: `fact_orders` has 99,441 rows, `fact_order_items` has 112,650 rows, `fact_payments` has 103,886 rows, and `dim_payment_type` has 5 rows.
