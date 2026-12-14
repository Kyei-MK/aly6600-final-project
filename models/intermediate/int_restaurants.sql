-- int_restaurants
-- Grain: one row per real restaurant (40).
-- Two jobs, both reshaping rather than cleaning:
--   1. Remove the duplicate ids. Ids 41 and 42 repeat ids 1 and 2 under a
--      different case and a trailing space, and own no menu items and no
--      orders (R5, R6). ROW_NUMBER keeps the lowest id for each name.
--   2. Split the name into its two facts (R7, R8). "Leafy Co #4" is the
--      chain Leafy Co at a location labelled #4. The chain decides the
--      cuisine, so the hierarchy is location -> chain -> cuisine.

WITH restaurant AS (
    SELECT *
    FROM {{ ref('stg_restaurants') }}
),

ranked_restaurant AS (
    SELECT
        restaurant.*,
        ROW_NUMBER() OVER (
            PARTITION BY LOWER(restaurant.restaurant_name)
            ORDER BY restaurant.restaurant_id
        ) AS name_rank
    FROM restaurant
)

SELECT
    restaurant_id,
    restaurant_name,
    TRIM(REGEXP_REPLACE(restaurant_name, r'#[0-9]+$', ''))      AS chain_name,
    COALESCE(
        CONCAT('Location #', REGEXP_EXTRACT(restaurant_name, r'#([0-9]+)$')),
        'Original location'
    )                                                         AS location_label,
    cuisine,
    zip,
    city,
    state,
    commission_rate,
    is_active
FROM ranked_restaurant
WHERE name_rank = 1
