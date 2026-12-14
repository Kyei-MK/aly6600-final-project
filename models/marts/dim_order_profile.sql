{{ config(materialized='table') }}

-- dim_order_profile   (how the order was paid and how it ended)
-- Grain: one row per combination of payment method and order status that
-- occurs (6). A junk dimension (Milestone 1, Table 15): two small labels
-- that would otherwise sit on every fact row as text. Codes are decoded
-- into words a manager would use, and revenue_treatment makes the rule
-- "only delivered orders count as sales" visible in one column (O21).

WITH order_profile AS (
    SELECT DISTINCT
        payment_method,
        order_status
    FROM {{ ref('int_orders') }}
)

SELECT
    FARM_FINGERPRINT(CONCAT(payment_method, '|', order_status))  AS order_profile_key,
    payment_method,
    CASE payment_method
        WHEN 'apple_pay' THEN 'Apple Pay'
        WHEN 'paypal'    THEN 'PayPal'
        WHEN 'card'      THEN 'Card'
        ELSE 'Other'
    END                                                          AS payment_method_label,
    CASE
        WHEN payment_method IN ('apple_pay', 'paypal') THEN 'Digital wallet'
        ELSE 'Card'
    END                                                          AS payment_type,
    order_status,
    CASE
        WHEN order_status = 'Delivered' THEN 'Counts toward sales'
        ELSE 'Excluded from sales'
    END                                                          AS revenue_treatment
FROM order_profile
