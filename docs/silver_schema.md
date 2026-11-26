# Silver Schema

Silver is the cleaned relational layer. Each table is built from one Bronze table. Bronze is only read. A failed check rolls the build back, so a bad run does not leave a half-replaced table.

This is not a star schema. Facts and dimensions are in [gold_schema.md](gold_schema.md).

Nine source files produce ten Silver tables. Geolocation keeps every observation and also writes one row per ZIP prefix. Reviews keep every source row and mark one canonical row per reviewed order.

## Tables

```mermaid
erDiagram
    customers ||--|| orders : "customer_id"
    orders ||--o{ order_items : "order_id"
    orders ||--o{ order_payments : "order_id"
    orders ||--o{ order_reviews : "order_id"
    products ||--o{ order_items : "product_id"
    sellers ||--o{ order_items : "seller_id"
    product_category_name_translation o|--o{ products : "product_category_name"

    customers {
        text customer_id PK
        text customer_unique_id
        text customer_state
    }
    orders {
        text order_id PK
        text customer_id
        text order_status
        timestamp order_purchase_timestamp
        date order_estimated_delivery_date
    }
    order_items {
        text order_id PK
        int order_item_id PK
        text product_id
        text seller_id
        numeric price
        numeric freight_value
    }
    order_payments {
        text order_id PK
        int payment_sequential PK
        text payment_type
        numeric payment_value
    }
    order_reviews {
        text review_id PK
        text order_id PK
        int review_score
        boolean is_canonical
    }
    products {
        text product_id PK
        text product_category_name
    }
    sellers {
        text seller_id PK
        text seller_state
    }
    product_category_name_translation {
        text product_category_name PK
        text product_category_name_english
    }
    geolocation {
        bigint source_row_number UK
        text geolocation_zip_code_prefix
        numeric geolocation_lat
        numeric geolocation_lng
    }
    geolocation_prefix {
        text geolocation_zip_code_prefix PK
        numeric geolocation_lat
        numeric geolocation_lng
        text coordinate_status
    }
```

`customer_id` is one row per order in this extract. `customer_unique_id` is the person and repeats across orders. Geolocation is drawn beside the other tables because a ZIP prefix has many observation rows. `geolocation_prefix` is the only geolocation result later used for approximate coordinates.

## Grain and keys

| Table | One row is | Key | SQL |
|---|---|---|---|
| `silver.customers` | one order-level customer | `customer_id` | `sql/silver/003_build_customers.sql` |
| `silver.orders` | one order | `order_id` | `sql/silver/002_build_orders.sql` |
| `silver.order_items` | one item inside an order | `(order_id, order_item_id)` | `sql/silver/007_build_order_items.sql` |
| `silver.order_payments` | one payment sequence inside an order | `(order_id, payment_sequential)` | `sql/silver/008_build_order_payments.sql` |
| `silver.order_reviews` | one review row | `(review_id, order_id)` | `sql/silver/009_build_order_reviews.sql` |
| `silver.products` | one product | `product_id` | `sql/silver/006_build_products.sql` |
| `silver.sellers` | one seller | `seller_id` | `sql/silver/004_build_sellers.sql` |
| `silver.product_category_name_translation` | one Portuguese category name | `product_category_name` | `sql/silver/005_build_category_translation.sql` |
| `silver.geolocation` | one source observation | `source_row_number` | `sql/silver/010_build_geolocation.sql` |
| `silver.geolocation_prefix` | one ZIP prefix | `geolocation_zip_code_prefix` | `sql/silver/010_build_geolocation.sql` |

## Rules that change the meaning of a row

- Orders keep all 99,441 source rows, all eight statuses, lifecycle nulls, and out-of-order timestamps. `unavailable` stays separate from `canceled`.
- Item `price` and `freight_value` stay on the item row. Payment value stays on the payment row.
- Reviews keep every source row. `is_canonical` is true for one row per reviewed order: the latest review answer timestamp, then review creation timestamp. Gold reads that flag. The other review rows stay in Silver.
- `silver.geolocation` keeps every observation. `silver.geolocation_prefix` collapses each ZIP prefix to one coordinate pair. Gold uses the prefix table for approximate customer and seller coordinates. The observation table is not loaded into Gold.
- Blank and whitespace-only text becomes null during the cast. Category translation and product attributes that were blank in the source stay nullable. Gold later labels a missing or untranslated category as `Unknown`.

Column meanings for the CSVs are in [data_dictionary.md](data_dictionary.md). The profiled source relationships are in [source_er_diagram.md](source_er_diagram.md).
