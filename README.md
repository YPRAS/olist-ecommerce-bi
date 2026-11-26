# Olist E-commerce BI Platform

Local business-intelligence pipeline for the [Brazilian E-Commerce Public Dataset by Olist](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce). Python loads the nine source files into PostgreSQL. SQL builds a cleaned Silver layer and a Gold star schema. Power BI answers a fixed set of commercial, customer, delivery, review, and seller questions.

## Questions the report answers

The commercial measure is Delivered Merchandise Value: the sum of item price on delivered orders. Freight and payment value stay separate.

1. How did delivered merchandise value, delivered order volume, and average order value move over time?
2. What share of placed orders is delivered, canceled, or unavailable, and what known item price sits on canceled orders that still have item rows?
3. Which categories contribute the most delivered merchandise value and units, and what average merchandise value does a category contribute when it appears on a delivered order?
4. What share of purchasing customers have more than one delivered order in this history, and what share of delivered orders and delivered merchandise value comes from the second or later order?
5. Of delivered orders with both a customer delivery timestamp and an estimated delivery date, what share arrived on time, how many days did delivery take, and how late were the late orders?
6. Among orders with one canonical review, what is the score pattern, and how do low scores differ between on-time and late deliveries?
7. Which sellers are associated with the most delivered merchandise value and units, and which are disproportionately associated with cancellations, late deliveries, or low review scores?
8. Which payment methods account for recorded payment value, and on what share of paid orders does each method appear?
9. Which customer states concentrate delivered merchandise value?

## Architecture

```mermaid
flowchart LR
    csv[Olist CSV files] --> bronze[bronze schema]
    bronze --> silver[silver schema]
    silver --> gold[gold schema]
    gold --> pbi[Power BI Import]
```

| Layer | Role |
|---|---|
| Bronze | Nine source tables. Columns stay text. Each load stages the CSV, requires the profiled row count, and replaces the table in one transaction. |
| Silver | Cleaned relational tables. Types, keys, and documented null handling. Bronze is only read. |
| Gold | Star schema. Three facts, at order, order-item, and payment grain. Power BI reads this schema. |
| Audit | `audit.bronze_load_run` stores one row per Bronze load. |

## Repository map

| Path | Contents |
|---|---|
| `scripts/data_profile/` | Source profilers |
| `scripts/bronze/` | Full loads and the Bronze audit log |
| `scripts/silver/` | One build script per Silver table |
| `scripts/gold/` | Order, item, and payment builds |
| `sql/bronze/`, `sql/silver/`, `sql/gold/`, `sql/audit/` | DDL and transformations |
| `docs/source_er_diagram.md` | Profiled source relationships |
| `docs/data_dictionary.md` | Source grain, keys, and columns |
| `docs/silver_schema.md` | Cleaned Silver tables |
| `docs/gold_schema.md` | Gold facts and dimensions |
| `docs/powerbi_measures.md` | Measures on the six report pages |
| `docs/dashboard_screenshots/` | One screenshot per page |

## Rebuild locally

Requirements: Python 3.12, PostgreSQL, and the `psycopg` driver.

```powershell
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -r requirements.txt
```

Create an empty database named `olist`. Copy `.env.example` and set the same five variables in the shell before each session. The scripts read the process environment. They do not open the `.env` file.

```powershell
$env:PGHOST = "localhost"
$env:PGPORT = "5432"
$env:PGDATABASE = "olist"
$env:PGUSER = "postgres"
$env:PGPASSWORD = "your_password"
```

Download the nine Olist CSVs from Kaggle and place them, unchanged, in `data/source/olist/`. Those files stay out of Git.

From the repository root, create the Bronze and audit tables, then load:

```powershell
psql -h localhost -U postgres -d olist -f sql/bronze/000_create_bronze_schema.sql
psql -h localhost -U postgres -d olist -f sql/bronze/001_create_olist_customers.sql
psql -h localhost -U postgres -d olist -f sql/bronze/002_create_olist_orders.sql
psql -h localhost -U postgres -d olist -f sql/bronze/003_create_olist_order_items.sql
psql -h localhost -U postgres -d olist -f sql/bronze/004_create_olist_order_payments.sql
psql -h localhost -U postgres -d olist -f sql/bronze/005_create_olist_order_reviews.sql
psql -h localhost -U postgres -d olist -f sql/bronze/006_create_olist_products.sql
psql -h localhost -U postgres -d olist -f sql/bronze/007_create_olist_sellers.sql
psql -h localhost -U postgres -d olist -f sql/bronze/008_create_olist_geolocation.sql
psql -h localhost -U postgres -d olist -f sql/bronze/009_create_product_category_name_translation.sql
psql -h localhost -U postgres -d olist -f sql/audit/001_create_bronze_load_run.sql

python .\scripts\bronze\load_bronze_customers.py
python .\scripts\bronze\load_bronze_orders.py
python .\scripts\bronze\load_bronze_order_items.py
python .\scripts\bronze\load_bronze_order_payments.py
python .\scripts\bronze\load_bronze_order_reviews.py
python .\scripts\bronze\load_bronze_products.py
python .\scripts\bronze\load_bronze_sellers.py
python .\scripts\bronze\load_bronze_geolocation.py
python .\scripts\bronze\load_bronze_category_translation.py
```

Each Bronze loader prints a row count that must match the profiled CSV count. A wrong count leaves the existing rows in place. Logs go to the terminal and `logs/bronze_load.log`.

Silver builds can run in any order. Each script replaces its own table inside one transaction.

```powershell
python .\scripts\silver\build_silver_orders.py
python .\scripts\silver\build_silver_customers.py
python .\scripts\silver\build_silver_sellers.py
python .\scripts\silver\build_silver_category_translation.py
python .\scripts\silver\build_silver_products.py
python .\scripts\silver\build_silver_order_items.py
python .\scripts\silver\build_silver_order_payments.py
python .\scripts\silver\build_silver_order_reviews.py
python .\scripts\silver\build_silver_geolocation.py
```

Gold has a required order. The order build drops the item and payment facts because they reference the shared dimensions. Run the item build and the payment build again after every order rebuild.

```powershell
python .\scripts\gold\build_gold_orders.py
python .\scripts\gold\build_gold_order_items.py
python .\scripts\gold\build_gold_payments.py
```

Connect Power BI Desktop to the `gold` schema in Import mode. The report file stays on the local machine. The six pages are in `docs/dashboard_screenshots/`, and the measure definitions are in `docs/powerbi_measures.md`.

## Current scope

Built and checked against the warehouse: Bronze reload safety, all nine Silver tables, the Gold star, and the six Power BI pages.

Still open on the report: a title on each page, and a page navigator on every page. The navigator is on the Commercial page only.

Later, and not in this repository yet: simulated historical batches, Airflow, and AWS.

## Dataset

The source files are the public Olist dataset on Kaggle. This repository stores the pipeline and the documentation. It does not redistribute the CSVs.
