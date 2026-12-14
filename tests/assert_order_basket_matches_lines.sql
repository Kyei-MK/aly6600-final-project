-- Custom test: the two facts must tell the same story.
-- basket_amount in fct_order is the sum of the order's lines. If it ever
-- disagreed with fct_order_line, an average basket by cuisine (fct_order)
-- and sales by cuisine (fct_order_line) would give two answers to one
-- question, which is what the flat table did in Milestone 2 (S3).
-- Returns every order whose basket differs from its lines.

WITH line_total AS (
    SELECT
        order_id,
        COALESCE(SUM(gross_sales_amount), 0) AS lines_gross_sales
    FROM {{ ref('fct_order_line') }}
    GROUP BY order_id
)

SELECT
    ord.order_id,
    ord.basket_amount,
    line_total.lines_gross_sales
FROM {{ ref('fct_order') }} AS ord
LEFT JOIN line_total
       ON ord.order_id = line_total.order_id
WHERE line_total.order_id IS NULL
   OR COALESCE(ord.basket_amount, 0) <> line_total.lines_gross_sales
