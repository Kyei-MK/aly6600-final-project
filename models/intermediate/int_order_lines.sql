-- int_order_lines
-- Grain: one row per item on an order, (order_id, item_id) unique.
-- 5,011 staging rows become 4,988 lines.
--
-- 23 (order_id, item_id) pairs appear twice in the export (O7). For three
-- milestones I folded them with the lower quantity and the larger discount,
-- and that rule was wrong. Only 3 of the 23 pairs are true copies once the
-- columns are cleaned in staging (orders 101459, 101898 and 102579). The
-- other 20 hold different quantities or discounts, so they are two real
-- lines of the same item, and keeping the lower quantity threw real units
-- and sales away.
-- The rule now has two steps:
--   1. SELECT DISTINCT removes rows that are identical after cleaning,
--      which is the definition of an entry made twice.
--   2. GROUP BY adds up whatever still shares an (order_id, item_id),
--      so both real lines count and the grain stays one row per item.
-- SUM skips NULL, so a placeholder quantity (99, NULL since staging) adds
-- no units and no sales, and order 101580 item 33 keeps its 1 real unit.
-- The order level columns can sit in the GROUP BY because FD2 had zero
-- breaks (NB1): every line of an order carries the same values.

WITH staged_line AS (
    SELECT *
    FROM {{ ref('stg_orders') }}
),

distinct_line AS (
    -- Step 1. One row for each entry that is identical after cleaning
    SELECT DISTINCT *
    FROM staged_line
)

-- Step 2. Real lines of the same item are added together
SELECT
    distinct_line.order_id,
    distinct_line.item_id,
    distinct_line.order_datetime,
    DATE(distinct_line.order_datetime)                            AS order_date,
    distinct_line.customer_id,
    distinct_line.restaurant_id,
    distinct_line.driver_id,
    distinct_line.payment_method,
    distinct_line.order_status,
    distinct_line.tip_amount,
    distinct_line.unit_price,
    SUM(distinct_line.quantity)                                   AS quantity,
    SUM(distinct_line.discount_amount)                            AS discount_amount,
    -- NULL only when every row of the item had the placeholder quantity
    SUM(distinct_line.unit_price * distinct_line.quantity)        AS gross_sales_amount,
    COUNT(*)                                                      AS source_lines_combined
FROM distinct_line
GROUP BY
    distinct_line.order_id,
    distinct_line.item_id,
    distinct_line.order_datetime,
    distinct_line.customer_id,
    distinct_line.restaurant_id,
    distinct_line.driver_id,
    distinct_line.payment_method,
    distinct_line.order_status,
    distinct_line.tip_amount,
    distinct_line.unit_price
