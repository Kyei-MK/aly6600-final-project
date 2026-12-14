-- Custom test: the point in time joins must not fan out or drop lines.
-- fct_order_line joins dim_customer and dim_restaurant on the natural key
-- AND a date range. If two versions of one customer ever covered the same
-- date, a line would match both and be written twice. If a gap opened, an
-- INNER JOIN would drop it. Either way the row count and the gross sales
-- of the fact would stop matching int_order_lines, its only input.
-- Returns a row (fails) when the two tables disagree.

WITH fact_totals AS (
    SELECT
        COUNT(*)                            AS line_rows,
        COALESCE(SUM(gross_sales_amount), 0) AS gross_sales
    FROM {{ ref('fct_order_line') }}
),

source_totals AS (
    SELECT
        COUNT(*)                            AS line_rows,
        COALESCE(SUM(gross_sales_amount), 0) AS gross_sales
    FROM {{ ref('int_order_lines') }}
)

SELECT
    fact_totals.line_rows   AS fact_rows,
    source_totals.line_rows AS source_rows,
    fact_totals.gross_sales AS fact_gross_sales,
    source_totals.gross_sales AS source_gross_sales
FROM fact_totals
CROSS JOIN source_totals
WHERE fact_totals.line_rows <> source_totals.line_rows
   OR fact_totals.gross_sales <> source_totals.gross_sales
