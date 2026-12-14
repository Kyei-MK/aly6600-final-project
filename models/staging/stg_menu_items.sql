-- stg_menu_items
-- Grain: one row per menu item (214), Item 51 included even though
-- nobody has ordered it (M6). In Milestone 2 the item table was built
-- from orders and lost Item 51, which is why the star reads menu_items.
-- base_price is renamed current_menu_price because it is today's price
-- only (O17). The price actually paid stays on the fact row.

WITH source AS (
    SELECT *
    FROM {{ source('metroeats', 'menu_items') }}
),

renamed AS (
    SELECT
        CAST(item_id AS INT64)         AS item_id,
        CAST(restaurant_id AS INT64)   AS restaurant_id,
        TRIM(item_name)                AS item_name,
        INITCAP(TRIM(item_category))   AS item_category,
        CAST(base_price AS NUMERIC)    AS current_menu_price
    FROM source
)

SELECT *
FROM renamed
