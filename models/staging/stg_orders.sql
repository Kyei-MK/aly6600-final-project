-- stg_orders
-- Grain: one row per row of the raw export (5,011). No rows are removed here.
-- Staging only cleans, renames and casts. Three cleaning rules from my
-- Milestone 1 list (Table 11) are applied once, so no model downstream
-- has to remember them:
--   quantity 99 is a placeholder, so it becomes NULL (unknown)      (O9)
--   order_status is spelled 5 ways, INITCAP leaves Delivered/Cancelled (O11)
--   payment_method is spelled 5 ways, LOWER leaves 3 values          (O11)
-- The copied customer, restaurant and item descriptions are not carried.
-- Those copies are where the data drifted (Round Rock, 15 category
-- spellings), so the star takes every description from its own table.
-- line_total is dropped because it is unit_price x quantity (FD7).

WITH source AS (
    SELECT *
    FROM {{ source('metroeats', 'orders') }}
),

renamed AS (
    SELECT
        -- keys
        CAST(order_id AS INT64)              AS order_id,
        CAST(item_id AS INT64)               AS item_id,
        CAST(customer_id AS INT64)           AS customer_id,
        CAST(restaurant_id AS INT64)         AS restaurant_id,
        CAST(driver_id AS INT64)             AS driver_id,

        -- when the order was placed, local time with no zone (O23)
        CAST(order_datetime AS DATETIME)     AS order_datetime,

        -- line level values
        CAST(unit_price AS NUMERIC)          AS unit_price,
        NULLIF(CAST(quantity AS INT64), 99)  AS quantity,
        CAST(discount AS NUMERIC)            AS discount_amount,

        -- order level values, repeated on every line of the order
        CAST(tip AS NUMERIC)                 AS tip_amount,
        LOWER(TRIM(payment_method))          AS payment_method,
        INITCAP(TRIM(order_status))          AS order_status
    FROM source
)

SELECT *
FROM renamed
