/* =====================================================================
   ALY6600 Data Warehousing & Querying
   Final Project: Milestone 4
   Student : KWAKU KYEI MANU | NUID: 003157313
   Date : Friday, December 18, 2026
   FILE: DASHBOARD CHECKS
   =====================================================================

   What this file does
     The Tableau dashboard reads the star schema in final_project live.
     Each query here asks the star the same question one dashboard view
     asks, so the number on screen can be checked against SQL before the
     dashboard is shared. Query ids D1 to D5 match the views:
       D1  KPI band            delivered net sales, orders, average order
                               value, commission, cancellation rate
       D2  Monthly trend       delivered net sales by full month with a
                               three month moving average
       D3  Commission by city  restaurants ranked inside each city, share
                               of the city's commission and status
       D4  Demand by hour      delivered orders by hour and day type
       D5  Loyalty tiers       orders per customer and average order
                               value by the tier held on each order date
   Every query reads fct_ and dim_ tables only, never the raw export.

   Conventions (same as Milestones 1 to 3)
     Keywords in UPPERCASE, names in lowercase, aliases say what one row
     is, one JOIN per line with its ON under it, money rounded only in the
     final SELECT.
   ===================================================================== */


/* =====================================================================
   SETUP  Default project and dataset (Session Mode ON)
   ===================================================================== */
SET @@dataset_project_id = 'project-89403b34-c9a3-4fc8-9d4';
SET @@dataset_id = 'final_project';


/* =====================================================================
   D1. How big is the business, and how much of it is lost to
       cancellation? (KPI band, all dates)
   ===================================================================== */
SELECT
    ROUND(SUM(IF(order_profile.order_status = 'Delivered',
                 line.net_sales_amount, 0)), 2)                     AS delivered_net_sales,
    COUNT(DISTINCT IF(order_profile.order_status = 'Delivered',
                      line.order_id, NULL))                         AS delivered_orders,
    ROUND(SUM(IF(order_profile.order_status = 'Delivered',
                 line.net_sales_amount, 0))
          / COUNT(DISTINCT IF(order_profile.order_status = 'Delivered',
                              line.order_id, NULL)), 2)             AS avg_order_value,
    ROUND(SUM(IF(order_profile.order_status = 'Delivered',
                 line.commission_amount, 0)), 2)                    AS commission_earned,
    ROUND(100 * COUNT(DISTINCT IF(order_profile.order_status = 'Cancelled',
                                  line.order_id, NULL))
              / COUNT(DISTINCT line.order_id), 1)                   AS cancellation_rate_pct
FROM fct_order_line AS line
INNER JOIN dim_order_profile AS order_profile
        ON line.order_profile_key = order_profile.order_profile_key;
-- Screenshot: D1.png
-- Result: 83,144.88 | 2,303 orders | 36.10 | 13,764.00 | 11.4%


/* =====================================================================
   D2. Is the August peak a trend or a single good month?
       (monthly trend view, full months only)
   ===================================================================== */
WITH monthly_sales AS (
    SELECT
        calendar.month_start_date,
        SUM(line.net_sales_amount) AS net_sales
    FROM fct_order_line AS line
    INNER JOIN dim_date AS calendar
            ON line.date_key = calendar.date_key
    INNER JOIN dim_order_profile AS order_profile
            ON line.order_profile_key = order_profile.order_profile_key
    WHERE order_profile.order_status = 'Delivered'
      AND calendar.month_coverage = 'Full month'
    GROUP BY calendar.month_start_date
)
SELECT
    FORMAT_DATE('%Y-%m', month_start_date)  AS sales_month,
    ROUND(net_sales, 2)                     AS net_sales,
    ROUND(AVG(net_sales) OVER (
        ORDER BY month_start_date
        ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
    ), 2)                                   AS moving_average_3_months
FROM monthly_sales
ORDER BY month_start_date;
-- Screenshot: D2.png
-- Result: 13 rows. Peak 2024-08 at 7,692.44. The moving average stays
-- between 5,956.61 and 6,755.01.


/* =====================================================================
   D3. Which restaurants carry MetroEats' commission in each city, and
       how much of it sits with partners who are now inactive?
       (commission by city view, delivered orders, 2024)
   ===================================================================== */
WITH restaurant_commission AS (
    SELECT
        restaurant.city,
        restaurant.restaurant_name,
        restaurant.activity_status,
        SUM(line.commission_amount) AS commission_2024
    FROM fct_order_line AS line
    INNER JOIN dim_restaurant AS restaurant
            ON line.restaurant_key = restaurant.restaurant_key
    INNER JOIN dim_date AS calendar
            ON line.date_key = calendar.date_key
    INNER JOIN dim_order_profile AS order_profile
            ON line.order_profile_key = order_profile.order_profile_key
    WHERE order_profile.order_status = 'Delivered'
      AND calendar.year_number = 2024
    GROUP BY
        restaurant.city,
        restaurant.restaurant_name,
        restaurant.activity_status
)
SELECT
    city,
    restaurant_name,
    activity_status,
    ROUND(commission_2024, 2)                                  AS commission_2024,
    ROUND(100 * commission_2024
              / SUM(commission_2024) OVER (PARTITION BY city), 1) AS pct_of_city_commission
FROM restaurant_commission
ORDER BY
    city,
    commission_2024 DESC;
-- Screenshot: D3.png
-- Result: Seattle, Smoke Stack #3, 1,317.98, 67.7% of the city.
-- Boston's top earner El Toro #4 (31.5%) and Portland's Green Fork
-- (40.6%) are Inactive.


/* =====================================================================
   D4. When should drivers be on the road?
       (demand heat map, delivered orders, full months only)
   ===================================================================== */
SELECT
    time_of_day.hour_24,
    time_of_day.day_part,
    COUNT(DISTINCT IF(calendar.day_type = 'Weekday', ord.order_id, NULL))  AS weekday_orders,
    COUNT(DISTINCT IF(calendar.day_type = 'Weekend', ord.order_id, NULL))  AS weekend_orders
FROM fct_order AS ord
INNER JOIN dim_time_of_day AS time_of_day
        ON ord.time_of_day_key = time_of_day.time_of_day_key
INNER JOIN dim_date AS calendar
        ON ord.date_key = calendar.date_key
INNER JOIN dim_order_profile AS order_profile
        ON ord.order_profile_key = order_profile.order_profile_key
WHERE order_profile.order_status = 'Delivered'
  AND calendar.month_coverage = 'Full month'
GROUP BY
    time_of_day.hour_24,
    time_of_day.day_part
ORDER BY time_of_day.hour_24;
-- Screenshot: D4.png
-- Result: 24 rows. 18:00 is the busiest weekday hour (162 orders) and
-- 18:00 and 19:00 the busiest weekend hours (59 each). Lunch peaks at
-- 12:00 on weekdays (154) but at 13:00 at the weekend (53).


/* =====================================================================
   D5. Do higher loyalty tiers order more often or spend more?
       (loyalty view, delivered orders, tier held on each order date)
   ===================================================================== */
SELECT
    customer.loyalty_tier,
    COUNT(DISTINCT customer.customer_id)                               AS customers,
    COUNT(*)                                                           AS delivered_orders,
    ROUND(COUNT(*) / COUNT(DISTINCT customer.customer_id), 1)          AS orders_per_customer,
    ROUND(AVG(ord.basket_amount), 2)                                   AS avg_basket
FROM fct_order AS ord
INNER JOIN dim_customer AS customer
        ON ord.customer_key = customer.customer_key
INNER JOIN dim_order_profile AS order_profile
        ON ord.order_profile_key = order_profile.order_profile_key
WHERE order_profile.order_status = 'Delivered'
GROUP BY customer.loyalty_tier
ORDER BY avg_basket DESC;
-- Screenshot: D5.png
-- Result: Silver 72 customers, 11.6 orders each, basket 39.04 |
-- Gold 64, 11.2, 38.59 | Bronze 64, 11.7, 36.96.

/* ========================= END OF FILE ============================== */
