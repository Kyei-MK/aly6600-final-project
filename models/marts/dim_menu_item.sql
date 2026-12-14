{{ config(materialized='table') }}

-- dim_menu_item   (what was ordered)
-- Grain: one row per menu item (214), built from menu_items so that
-- Item 51, which nobody has ordered, is still a row (M6, Milestone 2 B4).
-- All attributes are Type 1. item_category is taken from menu_items,
-- where it is spelled one way, not from orders, where it was spelled
-- fifteen ways (Observation 3).
-- The owning restaurant's name and cuisine are flattened in, so a
-- question about items by cuisine needs one join, not two.
-- item_label exists because every item_name is just "Item" and the id
-- (M4). Until MetroEats sends real names, the label at least says what
-- kind of thing the item is.

WITH menu_item AS (
    SELECT *
    FROM {{ ref('stg_menu_items') }}
),

restaurant AS (
    SELECT *
    FROM {{ ref('int_restaurants') }}
)

SELECT
    FARM_FINGERPRINT(CAST(menu_item.item_id AS STRING))       AS menu_item_key,
    menu_item.item_id,
    menu_item.item_name,
    CONCAT(menu_item.item_category, ' ', CAST(menu_item.item_id AS STRING))
                                                              AS item_label,
    menu_item.item_category,
    menu_item.current_menu_price,
    CASE
        WHEN menu_item.current_menu_price < 10 THEN 'Under 10'
        WHEN menu_item.current_menu_price < 17 THEN '10 to 16.99'
        ELSE '17 and over'
    END                                                       AS price_band,
    restaurant.restaurant_name,
    restaurant.cuisine
FROM menu_item
LEFT JOIN restaurant
       ON menu_item.restaurant_id = restaurant.restaurant_id
