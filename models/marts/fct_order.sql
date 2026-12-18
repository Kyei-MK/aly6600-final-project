{{ config(materialized='table', cluster_by=['date_key', 'customer_key']) }}

-- fct_order   (companion fact at the order grain)
-- Grain: one row per customer order, 2,600 rows.
-- tip is true for an order and not for a line (O12, O13). Milestone 1
-- left two options open, allocate it across the lines or keep a second
-- fact, and Evolution Note #1 chose the second unless MetroEats gave me an
-- allocation rule it trusts. It has not, so tip lives here, once per
-- order, and shares every dimension with fct_order_line except the item.
--
-- Facts
--   tip_amount     additive across orders. NULL means not recorded.
--   line_count     additive. Lines on the order.
--   units_ordered  additive. NULL lines are skipped by SUM.
--   basket_amount  additive across orders. It is the sum of the order's
--                  gross_sales_amount, so never add it to fct_order_line.

WITH ord AS (
    SELECT *
    FROM {{ ref('int_orders') }}
)

SELECT
    ord.order_id,
    calendar.date_key,
    time_of_day.time_of_day_key,
    customer.customer_key,
    restaurant.restaurant_key,
    driver.driver_key,
    order_profile.order_profile_key,
    ord.tip_amount,
    ord.line_count,
    ord.units_ordered,
    ord.basket_amount
FROM ord
LEFT JOIN {{ ref('dim_date') }} AS calendar
       ON ord.order_date = calendar.full_date
LEFT JOIN {{ ref('dim_time_of_day') }} AS time_of_day
       ON EXTRACT(HOUR FROM ord.order_datetime) = time_of_day.hour_24
LEFT JOIN {{ ref('dim_customer') }} AS customer
       ON ord.customer_id = customer.customer_id
      AND ord.order_date BETWEEN customer.effective_date AND customer.expiration_date
LEFT JOIN {{ ref('dim_restaurant') }} AS restaurant
       ON ord.restaurant_id = restaurant.restaurant_id
      AND ord.order_date BETWEEN restaurant.effective_date AND restaurant.expiration_date
LEFT JOIN {{ ref('dim_driver') }} AS driver
       ON ord.driver_id = driver.driver_id
LEFT JOIN {{ ref('dim_order_profile') }} AS order_profile
       ON ord.payment_method = order_profile.payment_method
      AND ord.order_status = order_profile.order_status
