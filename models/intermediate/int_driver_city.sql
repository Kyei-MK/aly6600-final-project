-- int_driver_city
-- Grain: one row per driver (30).
-- drivers has no city column, yet every driver works in exactly one city
-- (D5), and region is not geography (D4). The city is derived here from
-- where each driver picked orders up. ROW_NUMBER keeps the busiest city,
-- so a future driver who works two cities still gets one stable value.

WITH driver_city_orders AS (
    SELECT
        ord.driver_id,
        restaurant.city,
        COUNT(*) AS orders_in_city
    FROM {{ ref('int_orders') }} AS ord
    INNER JOIN {{ ref('int_restaurants') }} AS restaurant
            ON ord.restaurant_id = restaurant.restaurant_id
    GROUP BY
        ord.driver_id,
        restaurant.city
),

ranked_city AS (
    SELECT
        driver_city_orders.*,
        ROW_NUMBER() OVER (
            PARTITION BY driver_city_orders.driver_id
            ORDER BY driver_city_orders.orders_in_city DESC, driver_city_orders.city
        ) AS city_rank
    FROM driver_city_orders
)

SELECT
    driver_id,
    city AS operating_city,
    orders_in_city
FROM ranked_city
WHERE city_rank = 1
