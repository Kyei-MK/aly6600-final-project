-- Custom test: money on an order line must make sense.
-- Every menu price is between 3.50 and 23.92 (M3) and every real quantity
-- is 1 to 3, so a line with a known quantity must have gross sales above
-- zero, and a discount (at most 3.00, O5) can never push net sales below
-- zero. A zero or negative amount would mean a bad price, a quantity that
-- slipped through as 0, or a discount larger than the line, and it would
-- understate delivered sales without any error.
-- Lines with a NULL quantity (the 99 placeholder) are skipped on purpose.

SELECT
    order_line_key,
    order_id,
    quantity,
    unit_price,
    gross_sales_amount,
    discount_amount,
    net_sales_amount
FROM {{ ref('fct_order_line') }}
WHERE quantity IS NOT NULL
  AND (
        gross_sales_amount <= 0
     OR net_sales_amount < 0
  )
