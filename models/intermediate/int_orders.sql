-- int_orders
-- Grain: one row per order (2,600).
-- tip belongs to the order, not the line (O12). Summed over lines it is
-- counted once per item and reads 11,194.00 instead of 5,831.50 (NG4).
-- This model collapses the lines first, so tip exists exactly once per
-- order before anything downstream can add it up.

WITH order_line AS (
    SELECT *
    FROM {{ ref('int_order_lines') }}
)

SELECT
    order_line.order_id,
    order_line.order_datetime,
    order_line.order_date,
    order_line.customer_id,
    order_line.restaurant_id,
    order_line.driver_id,
    order_line.payment_method,
    order_line.order_status,
    order_line.tip_amount,
    COUNT(*)                            AS line_count,
    SUM(order_line.quantity)            AS units_ordered,
    SUM(order_line.gross_sales_amount)  AS basket_amount
FROM order_line
GROUP BY
    order_line.order_id,
    order_line.order_datetime,
    order_line.order_date,
    order_line.customer_id,
    order_line.restaurant_id,
    order_line.driver_id,
    order_line.payment_method,
    order_line.order_status,
    order_line.tip_amount
