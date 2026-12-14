-- Custom test: an order's items must come from the restaurant the order
-- was placed with. restaurant can be reached from a line two ways, through
-- the order (restaurant_key) and through the item (dim_menu_item), and no
-- key forces them to agree. Milestone 1 checked this once by hand (NE4)
-- and said it should run after every load. If it broke, sales by cuisine
-- would change depending on which path a query happened to use.

SELECT
    line.order_line_key,
    line.order_id,
    restaurant.restaurant_name AS order_restaurant,
    menu_item.restaurant_name  AS item_restaurant
FROM {{ ref('fct_order_line') }} AS line
INNER JOIN {{ ref('dim_restaurant') }} AS restaurant
        ON line.restaurant_key = restaurant.restaurant_key
INNER JOIN {{ ref('dim_menu_item') }} AS menu_item
        ON line.menu_item_key = menu_item.menu_item_key
WHERE restaurant.restaurant_name <> menu_item.restaurant_name
