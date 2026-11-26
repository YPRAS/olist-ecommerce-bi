# Olist Source ER Diagram

## 1. Purpose

This document models the relationships observed in the downloaded Olist CSV
files. Cardinalities are based on profiling evidence from
`scripts/data_profile/profile_all_sources.py`, not only on the Kaggle relationship image.

This is a source relational model. The Gold star is documented separately in `docs/gold_schema.md`.

## 2. Verified Source Relationships

```mermaid
erDiagram
    CUSTOMERS ||--|| ORDERS : "customer_id"
    ORDERS ||--o{ ORDER_ITEMS : "order_id"
    PRODUCTS ||--|{ ORDER_ITEMS : "product_id"
    SELLERS ||--|{ ORDER_ITEMS : "seller_id"
    ORDERS ||--o{ ORDER_PAYMENTS : "order_id"
    ORDERS ||--o{ ORDER_REVIEWS : "order_id"
    CATEGORY_TRANSLATION o|--|{ PRODUCTS : "product_category_name"
    CUSTOMERS }o--o{ GEOLOCATION : "unsafe ZIP-prefix match"
    SELLERS }o--o{ GEOLOCATION : "unsafe ZIP-prefix match"

    CUSTOMERS {
        text customer_id PK
        text customer_unique_id
        text customer_zip_code_prefix
        text customer_city
        text customer_state
    }

    ORDERS {
        text order_id PK
        text customer_id FK
        text order_status
        timestamp order_purchase_timestamp
        timestamp order_approved_at
        timestamp order_delivered_carrier_date
        timestamp order_delivered_customer_date
        timestamp order_estimated_delivery_date
    }

    ORDER_ITEMS {
        text order_id PK,FK
        integer order_item_id PK
        text product_id FK
        text seller_id FK
        timestamp shipping_limit_date
        decimal price
        decimal freight_value
    }

    ORDER_PAYMENTS {
        text order_id PK,FK
        integer payment_sequential PK
        text payment_type
        integer payment_installments
        decimal payment_value
    }

    ORDER_REVIEWS {
        text review_id PK
        text order_id PK,FK
        integer review_score
        text review_comment_title
        text review_comment_message
        timestamp review_creation_date
        timestamp review_answer_timestamp
    }

    PRODUCTS {
        text product_id PK
        text product_category_name FK
        integer product_name_lenght
        integer product_description_lenght
        integer product_photos_qty
        decimal product_weight_g
        decimal product_length_cm
        decimal product_height_cm
        decimal product_width_cm
    }

    SELLERS {
        text seller_id PK
        text seller_zip_code_prefix
        text seller_city
        text seller_state
    }

    CATEGORY_TRANSLATION {
        text product_category_name PK
        text product_category_name_english
    }

    GEOLOCATION {
        text geolocation_zip_code_prefix
        decimal geolocation_lat
        decimal geolocation_lng
        text geolocation_city
        text geolocation_state
    }
```

## 3. Cardinality Evidence

### Customers and orders

- Every `orders.customer_id` matched a customer.
- `customer_id` is unique in customers and occurs at most once in orders.
- Observed relationship: exactly one customer row to exactly one order row.
- `customer_unique_id`, not `customer_id`, identifies repeat purchasers.

### Orders and order items

- Every item matched an order.
- One order can have up to 21 item rows.
- 775 orders have no item row.
- Relationship: one order to zero or many items.

### Products and order items

- Every item matched a product.
- Every product was referenced by at least one item in this extract.
- One product appears in up to 527 item rows.

### Sellers and order items

- Every item matched a seller.
- Every seller was referenced by at least one item in this extract.
- One seller appears in up to 2,033 item rows.
- One order can contain items from multiple sellers.

### Orders and payments

- Every payment row matched an order.
- One order has no payment row.
- One order can have up to 29 payment rows.
- Relationship: one order to zero or many payments.

### Orders and reviews

- Every review row matched an order.
- 768 orders have no review row.
- One order can have up to three review rows.
- Relationship: one order to zero or many reviews.

### Categories and products

- Translation keys are unique.
- Products contain 610 blank category names.
- Thirteen product rows use two nonblank category names absent from translation.
- A product therefore has zero or one matching translation row.

### Geography

- Geolocation ZIP prefixes repeat heavily.
- Customer and seller prefixes may be missing from geolocation.
- Raw prefix matching behaves as an optional many-to-many join.
- These lines are warnings, not approved analytical relationships.

## 4. Composite Keys

- Order items: (`order_id`, `order_item_id`)
- Payments: (`order_id`, `payment_sequential`)
- Reviews: (`review_id`, `order_id`)

The review composite is required because both individual columns repeat.

## 5. Fan-Out Warning

Order items, payments, and reviews are separate one-to-many children of orders.
Joining all three at detail grain can multiply rows.

Example:

- One order has three item rows.
- The same order has two payment rows.
- A direct item-to-payment join produces six rows.

Calculate or aggregate each fact-like source at its own grain before combining
order-level results.

## 6. Design Consequences

- Preserve the nine sources separately in Bronze.
- Do not enforce optional geography or category matches as mandatory Bronze
  foreign keys.
- Build a standardized one-row-per-ZIP-prefix Silver geography before map joins.
- Create a canonical one-review-per-order Silver rule for order-level review KPIs.
- Keep item, payment, and review facts separate in the analytical design.
- Design the Gold star schema only after explicitly selecting each fact grain.
