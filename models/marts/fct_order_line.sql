{{ config(materialized='table', cluster_by=['date_key', 'restaurant_key']) }}

-- fct_order_line   (the central fact of the star)
-- Grain: one row per menu item on a customer's order, 4,988 rows.
-- Transaction fact table. order_id stays on the row as a degenerate
-- dimension (DD) because it has no attributes left once the order's
-- descriptions have moved into the dimensions.
--
-- Facts
--   quantity            additive. NULL on the 61 placeholder lines.
--   unit_price          non additive. The price paid, kept for reference.
--   gross_sales_amount  additive. unit_price x quantity.
--   discount_amount     additive. NULL where no discount was recorded.
--   net_sales_amount    additive. gross minus discount, a missing discount
--                       read as none (same assumption as Milestone 2, A1).
--   commission_amount   additive. gross x the commission rate in force on
--                       the order date, so the non additive rate becomes
--                       an additive amount.
-- tip is not here. It is an order fact and lives in fct_order.
--
-- Every dimension is joined with LEFT JOIN, the date and hour included,
-- so each key comes from its dimension and the DAG shows all seven. If a key failed to match,
-- the row would stay with a NULL key and the not_null tests would fail
-- loudly. An INNER JOIN would drop the row and the sales with it, quietly.
-- The two Type 2 dimensions are matched on the order date as well as the
-- natural key, which picks the one version that was true that day.

WITH order_line AS (
    SELECT *
    FROM {{ ref('int_order_lines') }}
)

SELECT
    FARM_FINGERPRINT(
        CONCAT(CAST(order_line.order_id AS STRING), '-', CAST(order_line.item_id AS STRING))
    )                                                          AS order_line_key,
    order_line.order_id,
    calendar.date_key,
    time_of_day.time_of_day_key,
    customer.customer_key,
    restaurant.restaurant_key,
    menu_item.menu_item_key,
    driver.driver_key,
    order_profile.order_profile_key,
    order_line.quantity,
    order_line.unit_price,
    order_line.gross_sales_amount,
    order_line.discount_amount,
    order_line.gross_sales_amount
        - COALESCE(order_line.discount_amount, 0)              AS net_sales_amount,
    order_line.gross_sales_amount * restaurant.commission_rate AS commission_amount
FROM order_line
LEFT JOIN {{ ref('dim_date') }} AS calendar
       ON order_line.order_date = calendar.full_date
LEFT JOIN {{ ref('dim_time_of_day') }} AS time_of_day
       ON EXTRACT(HOUR FROM order_line.order_datetime) = time_of_day.hour_24
LEFT JOIN {{ ref('dim_customer') }} AS customer
       ON order_line.customer_id = customer.customer_id
      AND order_line.order_date BETWEEN customer.effective_date AND customer.expiration_date
LEFT JOIN {{ ref('dim_restaurant') }} AS restaurant
       ON order_line.restaurant_id = restaurant.restaurant_id
      AND order_line.order_date BETWEEN restaurant.effective_date AND restaurant.expiration_date
LEFT JOIN {{ ref('dim_menu_item') }} AS menu_item
       ON order_line.item_id = menu_item.item_id
LEFT JOIN {{ ref('dim_driver') }} AS driver
       ON order_line.driver_id = driver.driver_id
LEFT JOIN {{ ref('dim_order_profile') }} AS order_profile
       ON order_line.payment_method = order_profile.payment_method
      AND order_line.order_status = order_profile.order_status
