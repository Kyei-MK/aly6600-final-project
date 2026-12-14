-- int_order_lines
-- Grain: one row per item on an order, (order_id, item_id) unique.
-- 5,011 staging rows become 4,988 lines.
--
-- 23 (order_id, item_id) pairs appear twice in the export (O7). The
-- GROUP BY keeps every column that is the same on both rows of a pair
-- and folds the two columns that can disagree, using the rule I set in
-- Milestone 1 and kept in Milestone 2 (B6): the lower quantity and the
-- larger discount, so my own choice can never overstate sales.
-- MIN skips NULL, so a pair that says 1 and 99 keeps 1 (order 101580).
-- The order level columns can sit in the GROUP BY safely because FD2 had
-- zero breaks (NB1): every line of an order carries the same values.

WITH staged_line AS (
    SELECT *
    FROM {{ ref('stg_orders') }}
)

SELECT
    staged_line.order_id,
    staged_line.item_id,
    staged_line.order_datetime,
    DATE(staged_line.order_datetime)                   AS order_date,
    staged_line.customer_id,
    staged_line.restaurant_id,
    staged_line.driver_id,
    staged_line.payment_method,
    staged_line.order_status,
    staged_line.tip_amount,
    staged_line.unit_price,
    MIN(staged_line.quantity)                          AS quantity,
    MAX(staged_line.discount_amount)                   AS discount_amount,
    -- NULL when the quantity was the placeholder, so SUM leaves it out
    staged_line.unit_price * MIN(staged_line.quantity) AS gross_sales_amount,
    COUNT(*)                                           AS source_rows_folded
FROM staged_line
GROUP BY
    staged_line.order_id,
    staged_line.item_id,
    staged_line.order_datetime,
    staged_line.customer_id,
    staged_line.restaurant_id,
    staged_line.driver_id,
    staged_line.payment_method,
    staged_line.order_status,
    staged_line.tip_amount,
    staged_line.unit_price
