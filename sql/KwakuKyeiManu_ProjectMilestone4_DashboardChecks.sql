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
       D1  KPI band            delivered net sales, orders, commission,
                               share of commission from partners who
                               have left, cancellation rate
       D2  Monthly trend       delivered net sales by full month with a
                               three month moving average
       D3  Commission by city  every partner's commission, its share of
                               the city, its status and its last order
       D4  Demand by hour      delivered orders by hour and day type
       D5  Loyalty tiers       average order value and orders per
                               customer by the tier held on each order date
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
   D1. How big is the business, how much of MetroEats' own revenue came
       from partners who have since left, and how much is lost to
       cancellation? (KPI band, all dates)
   ---------------------------------------------------------------------
   Commission is the KPI the action turns on, because it is the money
   MetroEats keeps. The share from inactive partners measures the risk
   the rest of the dashboard explains.
   ===================================================================== */
SELECT
    ROUND(SUM(IF(order_profile.order_status = 'Delivered',
                 line.net_sales_amount, 0)), 2)                     AS delivered_net_sales,
    COUNT(DISTINCT IF(order_profile.order_status = 'Delivered',
                      line.order_id, NULL))                         AS delivered_orders,
    ROUND(SUM(IF(order_profile.order_status = 'Delivered',
                 line.commission_amount, 0)), 2)                    AS commission_earned,
    ROUND(100 * SUM(IF(order_profile.order_status = 'Delivered'
                       AND restaurant.activity_status = 'Inactive',
                       line.commission_amount, 0))
              / SUM(IF(order_profile.order_status = 'Delivered',
                       line.commission_amount, 0)), 1)              AS pct_commission_from_partners_who_left,
    ROUND(100 * COUNT(DISTINCT IF(order_profile.order_status = 'Cancelled',
                                  line.order_id, NULL))
              / COUNT(DISTINCT line.order_id), 1)                   AS cancellation_rate_pct
FROM fct_order_line AS line
INNER JOIN dim_order_profile AS order_profile
        ON line.order_profile_key = order_profile.order_profile_key
INNER JOIN dim_restaurant AS restaurant
        ON line.restaurant_key = restaurant.restaurant_key;
-- Screenshot: D1.png
-- Result: 83,144.88 | 2,303 orders | 13,764.00 | 12.5% | 11.4%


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
   D3. Which partners carry MetroEats' commission in each city, which of
       them have stopped trading, and when did they stop?
       (commission by city view, delivered orders, all dates)
   ---------------------------------------------------------------------
   The source keeps only today's active flag, with no end date (my
   Milestone 1 Prediction). The fact table still shows when a partner
   stopped, because its last delivered order is a date on the fact.
   ===================================================================== */
WITH restaurant_commission AS (
    SELECT
        restaurant.city,
        restaurant.restaurant_name,
        restaurant.activity_status,
        SUM(line.commission_amount)  AS commission_earned,
        MAX(calendar.full_date)      AS last_delivered_order
    FROM fct_order_line AS line
    INNER JOIN dim_restaurant AS restaurant
            ON line.restaurant_key = restaurant.restaurant_key
    INNER JOIN dim_date AS calendar
            ON line.date_key = calendar.date_key
    INNER JOIN dim_order_profile AS order_profile
            ON line.order_profile_key = order_profile.order_profile_key
    WHERE order_profile.order_status = 'Delivered'
    GROUP BY
        restaurant.city,
        restaurant.restaurant_name,
        restaurant.activity_status
)
SELECT
    city,
    restaurant_name,
    activity_status,
    ROUND(commission_earned, 2)                                    AS commission_earned,
    ROUND(100 * commission_earned
              / SUM(commission_earned) OVER (PARTITION BY city), 1) AS pct_of_city_commission,
    last_delivered_order
FROM restaurant_commission
ORDER BY
    city,
    commission_earned DESC;
-- Screenshot: D3.png
-- Result: 40 rows. Seattle's Smoke Stack #3 earns 67.0% of the city's
-- commission and San Francisco's Bangkok Bites #4 59.3%. All 11 inactive
-- partners took their last delivered order between 2024-05-10 (Patty
-- Palace #3) and 2024-11-21 (Noodle Bar), so every one of them left
-- during 2024. Their share of city commission is 38.6% in Portland
-- (Green Fork, last order 2024-10-19), 31.7% in Denver and 29.6% in
-- Boston (El Toro #4, the city's top earner, last order 2024-08-14).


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
   D5. Would loyalty spending be a better lever than partners? Do higher
       tiers order more often or spend more per order?
       (loyalty view, delivered orders, tier held on each order date)
   ===================================================================== */
SELECT
    customer.loyalty_tier,
    ROUND(SUM(line.net_sales_amount)
          / COUNT(DISTINCT line.order_id), 2)                AS avg_order_value,
    ROUND(COUNT(DISTINCT line.order_id)
          / COUNT(DISTINCT customer.customer_id), 2)         AS orders_per_customer
FROM fct_order_line AS line
INNER JOIN dim_customer AS customer
        ON line.customer_key = customer.customer_key
INNER JOIN dim_order_profile AS order_profile
        ON line.order_profile_key = order_profile.order_profile_key
WHERE order_profile.order_status = 'Delivered'
GROUP BY customer.loyalty_tier
ORDER BY avg_order_value DESC;
-- Screenshot: D5.png
-- Result: Silver 36.70 and 11.64 | Gold 36.53 and 11.23 |
-- Bronze 35.02 and 11.66. The spread is 1.68 an order and under half an
-- order per customer, so tier is not what moves spend.

/* ========================= END OF FILE ============================== */
