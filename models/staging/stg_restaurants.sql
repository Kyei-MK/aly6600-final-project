-- stg_restaurants
-- Grain: one row per restaurant id (42), including the two ids that
-- repeat a restaurant (41 and 42, R5). Staging does not decide which row
-- survives. That is reshaping, so it happens in int_restaurants.
-- TRIM removes the trailing space on "nonna's kitchen " so the duplicate
-- can be matched later. is_active arrives as 1 or 0 and becomes a BOOL.

WITH source AS (
    SELECT *
    FROM {{ source('metroeats', 'restaurants') }}
),

renamed AS (
    SELECT
        CAST(restaurant_id AS INT64)      AS restaurant_id,
        TRIM(restaurant_name)             AS restaurant_name,
        TRIM(cuisine)                     AS cuisine,
        CAST(zip AS STRING)               AS zip,
        TRIM(city)                        AS city,
        UPPER(TRIM(state))                AS state,
        CAST(commission_rate AS NUMERIC)  AS commission_rate,
        CAST(is_active AS BOOL)           AS is_active
    FROM source
)

SELECT *
FROM renamed
