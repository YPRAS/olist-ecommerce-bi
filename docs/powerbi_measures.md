# Power BI Measures

Power BI imports the Gold star. Relationships are many-to-one from each fact to its dimensions, and single direction. Purchase date is the active date role. `dim_date` is the date table. `year_month` sorts by `year_month_number`.

The facts are not related to each other. Repeat-purchase merchandise value passes later order ids from `fact_orders` to `fact_order_items`. Seller and category rates on the item fact count distinct `order_id`, because copied order flags repeat on every item of an order.

Monetary values are Brazilian reais. They are not adjusted for inflation. Delivered Merchandise Value is the commercial measure. It is the sum of item `price` where order status is `delivered`. It is not accounting revenue. Freight and payment value stay separate.

The unfiltered totals below are the figures checked against Gold. A year slicer on Commercial filters purchase date. Lifetime repeat attributes describe the whole extract, so a year slicer does not change Lifetime Repeat Purchasers.

Screenshots: [Commercial](dashboard_screenshots/commercial.png), [Categories](dashboard_screenshots/categories.png), [Customers](dashboard_screenshots/customers.png), [Delivery](dashboard_screenshots/delivery.png), [Reviews](dashboard_screenshots/reviews.png), [Sellers](dashboard_screenshots/sellers.png).

## Commercial

| Measure | Grain | Formula | Unfiltered result |
|---|---|---|---|
| Delivered Merchandise Value | order item | Sum of `price` on items whose order status is `delivered` | 13,221,498.11 |
| Delivered Orders | order | Count of orders whose status is `delivered` | 96,478 |
| Average Order Value | item value over orders | Delivered Merchandise Value / distinct delivered orders that have at least one item. Freight is excluded | 137.04 |
| Orders Placed | order | Count of orders, every status | 99,441 |
| Cancellation Rate | order | Canceled orders / Orders Placed. `unavailable` stays out of the numerator | 0.63% |
| Unavailable Order Rate | order | Unavailable orders / Orders Placed | 0.61% |
| Canceled Merchandise Value | order item | Sum of `price` on items whose order status is `canceled`. Canceled orders with no item row are absent from this amount | 95,235.27 |
| Payment Value | payment row | Sum of `payment_value` on every payment row, including freight and orders that were not delivered | 16,008,872.12 |
| Payment Method Order Usage | order and payment type | Distinct orders that use the method / distinct orders that have a payment row. One order can use more than one method, so the bars can add to more than 100% | Credit card 76.94% |

The monthly line is Delivered Merchandise Value by purchase `year_month`. The stacked bar is Orders Placed by purchase month and `order_status_group`. September and October 2018 have no delivered orders. `in_progress` includes orders that had not reached a final status when the extract ended on 17 October 2018.

## Categories

| Measure | Grain | Formula | Unfiltered result |
|---|---|---|---|
| Delivered Units | order item | Count of item rows whose order status is `delivered`. One item row is one unit | 110,197 |
| Delivered Merchandise Value | order item | Same commercial measure, grouped by `product_category_name_english` or `customer_state` | — |
| Average Category Contribution | item value over orders | Delivered Merchandise Value for the category / distinct delivered orders that contain that category. With no category selected, the card equals Average Order Value | 137.04 |

A missing or untranslated category is labeled `Unknown`. An order with more than one category counts once in each category, so category order counts are not added together to recover total orders.

The state chart uses `dim_customer.customer_state` on the item fact. São Paulo delivered merchandise value is 5,067,633.16.

## Customers

| Measure | Grain | Formula | Unfiltered result |
|---|---|---|---|
| Purchasing Customers | person | Distinct `customer_unique_id` with at least one delivered order | 93,358 |
| Lifetime Repeat Purchasers | person | Distinct people whose `lifetime_delivered_order_count` is 2 or more. The flag is repeated on every `customer_id` of that person, so the measure counts people | 2,801 |
| Lifetime Repeat Purchaser Rate | person | Lifetime Repeat Purchasers / Purchasing Customers | 3.00% |
| Subsequent Delivered Orders | order | Delivered orders whose `delivered_purchase_sequence` is greater than 1. Sequence is purchase timestamp, then `order_id`, inside `customer_unique_id` | 3,120 |
| Repeat Purchase Order Share | order | Subsequent Delivered Orders / Delivered Orders | 3.23% |
| Repeat Purchase Merchandise Value | order item | Sum of `price` on items that belong to those subsequent delivered orders | 383,419.07 |
| Repeat Purchase Merchandise Value Share | order item | Repeat Purchase Merchandise Value / Delivered Merchandise Value | 2.90% |

The table counts distinct `customer_unique_id` by `lifetime_delivered_order_count`. The 96,096 people include 2,738 with no delivered order. Lifetime classification uses the full extract.

## Delivery

| Measure | Grain | Formula | Unfiltered result |
|---|---|---|---|
| Eligible Delivered Orders | order | Delivered orders that have a customer delivery timestamp | 96,470 |
| On-Time Deliveries | order | Eligible orders whose customer delivery calendar date is on or before `order_estimated_delivery_date` | 89,936 |
| Late Deliveries | order | Eligible orders delivered after that calendar date | 6,534 |
| On-Time Delivery Rate | order | On-Time Deliveries / Eligible Delivered Orders | 93.23% |
| Late Delivery Rate | order | Late Deliveries / Eligible Delivered Orders | 6.77% |
| Average Delivery Time | order | Average of customer delivery timestamp minus purchase timestamp, in decimal days, for eligible orders. A negative duration is excluded | 12.56 days |
| Average Delay for Late Deliveries | order | Average of `delay_days` for late orders only | 11.30 days |

Eight delivered orders have no customer delivery timestamp. They stay in Delivered Orders and stay out of the delivery rates. The same calendar day counts as on time because the estimate is a date. March 2018 on-time rate is 81.04%. São Paulo on-time rate is 95.51%.

## Reviews

Review measures use the one canonical score on `fact_orders`. Score 1 or 2 is a low score.

| Measure | Grain | Formula | Unfiltered result |
|---|---|---|---|
| Reviewed Orders | order | Orders with a canonical review score | 98,673 |
| Average Review Score | order | Average canonical score over reviewed orders | 4.09 |
| Review Response Rate | order | Delivered orders with a canonical review / Delivered Orders | 99.33% |
| Low Score Orders | order | Reviewed orders with score 1 or 2 | 14,494 |
| Low Score Rate | order | Low Score Orders / Reviewed Orders | 14.69% |
| Average Review Score On Time | order | Average canonical score for reviewed orders that are on time | 4.29 |
| Low Score Rate On Time | order | Low scores among reviewed on-time orders | 9.27% |
| Average Review Score Late | order | Average canonical score for reviewed orders that are late | 2.27 |
| Low Score Rate Late | order | Low scores among reviewed late orders | 62.42% |
| Category Reviewed Orders | order, through items | Distinct reviewed orders that have an item row | 97,917 |
| Category Low Review Score Rate | order, through items | Distinct low-score reviewed orders in the category / distinct reviewed orders in the category | 14.19% |

The category rate is lower than the order-level 14.69% because 756 reviewed orders have no item row. A multi-category order counts in each of its categories. Among the 10 largest categories, `bed_bath_table` has the highest low-score rate at 16.76%.

## Sellers

Seller amounts are associations. A multi-seller order counts in each of its sellers. Canceled orders with no item row cannot be attributed to a seller.

| Measure | Grain | Formula | Unfiltered result |
|---|---|---|---|
| Active Sellers | seller | Distinct `seller_id` with at least one delivered item | 2,970 |
| Delivered Merchandise Value | order item | Sum of delivered `price` by seller | Top seller 226,987.93 |
| Delivered Units | order item | Count of delivered item rows by seller | Top seller 1,996 |
| Seller Cancellation Involvement Rate | order and seller | Distinct canceled orders that contain the seller's item / distinct placed orders that contain the seller's item | 0.47% |
| Seller Late Involvement Rate | order and seller | Distinct late orders that contain the seller's item / distinct delivery-eligible orders that contain the seller's item | 6.77% |
| Large Seller Cancellation Involvement Rate | order and seller | Same cancellation rate, for sellers with at least 50 placed orders in the denominator | Top of that set 5.66% |
| Large Seller Late Involvement Rate | order and seller | Same late rate, for sellers with at least 50 delivery-eligible orders in the denominator | Top of that set 30.14% |
| Large Seller Low Review Score Rate | order and seller | Distinct low-score reviewed orders for the seller / distinct reviewed orders for the seller, for sellers with at least 50 reviewed orders in the denominator | Top of that set 61.40% |

The page-level cancellation rate is 0.47%, below the order-level 0.63%, because 164 canceled orders have no item row.
