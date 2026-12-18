/* =====================================================================
   ALY6600 Data Warehousing & Querying
   Final Project: Milestone 3
   Student : KWAKU KYEI MANU | NUID: 003157313
   Date : Monday, December 14, 2026 (results refreshed Friday, December 18, 2026)
   FILE 2 OF 3: ANALYTICAL QUERIES WITH WINDOW FUNCTIONS
   =====================================================================

   What this file answers
     Three business questions asked of the finished star schema that dbt
     built in final_project. Query ids W1 to W3. Each opens with its
     question, and the reading of the result sits under it. Each result
     screenshot is named after its query id (W1.png, W2.png, W3.png).
     The results noted under W1 and W2 were refreshed in Milestone 4,
     after int_order_lines stopped dropping the second real line of the
     20 repeated items. W3 counts orders and gaps, so it did not move.

   Tables read (all built by dbt, nothing here changes data)
     fct_order_line, fct_order
     dim_date, dim_customer, dim_restaurant, dim_order_profile

   Window techniques and where they appear
     Ranking function (RANK, ROW_NUMBER)        W2, W3
     Running total (SUM OVER ... ROWS)          W1
     Moving average (AVG OVER ... ROWS)         W1
     LAG comparison                             W1, W2, W3
     CTEs combined with window functions        W1, W2, W3

   What the star changed compared with Milestone 2
     The four cleaning rules I repeated in every Milestone 2 query
     (UPPER on status, NULLIF on quantity, tip collapsed per order, NULL
     read on purpose) now live in the build. Here a delivered filter is
     one equality on dim_order_profile, sales are a column, and tip is
     read from fct_order, where it exists once per order.

   Conventions (same as Milestones 1 and 2)
     Keywords in UPPERCASE, names in lowercase, aliases say what one row
     is, one JOIN per line with its ON under it, money rounded only in the
     final SELECT, and every window says exactly which rows it sees.
   ===================================================================== */


/* =====================================================================
   SETUP  Default project and dataset (Session Mode ON)
   ===================================================================== */
SET @@dataset_project_id = 'project-89403b34-c9a3-4fc8-9d4';
SET @@dataset_id = 'final_project';

-- Quick check that both defaults took
SELECT
    @@dataset_project_id AS project,
    @@dataset_id         AS dataset;
-- Returns project = project-89403b34-c9a3-4fc8-9d4, dataset = final_project
-- (a setup check, so no screenshot)


/* =====================================================================
   W1. How did delivered net sales move from one month to the next, how
       did the total build up through each year, and once single months
       are smoothed with a three month moving average, is there a real
       trend behind the August spike I found in Milestone 2 (A1)?
   ---------------------------------------------------------------------
   Techniques:  CTE, LAG, running total, moving average
   Why windows: the question needs every month kept as its own row while
   it is compared with the month before it (LAG), added to the months
   before it (running SUM) and averaged with its neighbours (moving AVG).
   GROUP BY alone would collapse the months it has to compare.
   Choices:
     Only 'Full month' rows are read, so February 2025, four days long,
     cannot look like a collapse (O22, now a column of dim_date).
     The running total is partitioned by year so it restarts in January.
     LAG is not partitioned, so January 2025 is compared with December
     2024, which is the comparison a manager would expect.
     Both frames use ROWS, which counts months one by one. With no frame,
     BigQuery would default to a RANGE frame.
     net_sales_amount is NULL on the 61 placeholder lines, and SUM skips
     them, so 99 can no longer reach a total.
   ===================================================================== */
WITH monthly_sales AS (
    -- One row per full month, delivered orders only
    SELECT
        calendar.year_number,
        calendar.month_start_date,
        COUNT(DISTINCT line.order_id)  AS delivered_orders,
        SUM(line.net_sales_amount)     AS net_sales
    FROM fct_order_line AS line
    INNER JOIN dim_date AS calendar
            ON line.date_key = calendar.date_key
    INNER JOIN dim_order_profile AS order_profile
            ON line.order_profile_key = order_profile.order_profile_key
    WHERE order_profile.order_status = 'Delivered'
      AND calendar.month_coverage = 'Full month'
    GROUP BY
        calendar.year_number,
        calendar.month_start_date
)
SELECT
    FORMAT_DATE('%Y-%m', month_start_date)  AS sales_month,
    delivered_orders,
    ROUND(net_sales, 2)                     AS net_sales,
    ROUND(net_sales - LAG(net_sales) OVER (
        ORDER BY month_start_date
    ), 2)                                   AS change_from_previous_month,
    ROUND(SUM(net_sales) OVER (
        PARTITION BY year_number
        ORDER BY month_start_date
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
    ), 2)                                   AS year_to_date_net_sales,
    ROUND(AVG(net_sales) OVER (
        ORDER BY month_start_date
        ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
    ), 2)                                   AS moving_average_3_months
FROM monthly_sales
ORDER BY month_start_date;
-- Screenshot: W1.png
-- Result: 13 rows, 2024-01 to 2025-01.
--
-- The year to date column ends 2024 at 75,744.78, an average month of
-- 6,312.07. That is 359.07 more than the 75,385.71 my Milestone 2 A1
-- query reported, and the difference is the second real line of the
-- repeated items that the old lower quantity rule threw away. August
-- still stands out, 1,569.15 above July. The moving average, however,
-- never leaves a narrow band between 5,956.61 and 6,755.01, and its
-- highest point in September is August being carried forward, not a new
-- level of demand. So 2024 was flat with one good month, and I would not
-- plan capacity around a seasonal peak. The one hopeful sign is January
-- 2025: at 6,876.52 it is the best month after August and 258.01 above
-- January 2024, the first like for like rise the data allows. The first two moving averages use
-- fewer than three months, because no earlier months exist.


/* =====================================================================
   W2. Within each city, which restaurants earned MetroEats the most
       commission on delivered orders in 2024, what share of the city's
       commission does each one hold, and how far is each behind the
       restaurant ranked just above it?
   ---------------------------------------------------------------------
   Techniques:  CTE, RANK, SUM OVER for a share, LAG for the gap, top N
                per group
   Why windows: a rank, a share and a gap all compare one restaurant with
   the others in its city, while each restaurant must stay on its own row.
   Choices:
     PARTITION BY city restarts the rank, the share and the gap in every
     city. Without it, Seattle's leader would be compared with Austin's.
     commission_amount is already priced at the rate in force on each
     order date (Type 2 on commission_rate), so this sums a stored fact
     instead of multiplying by today's rate as Milestone 2 (A2) had to.
     The CTE groups by restaurant_name, not restaurant_key, so a
     restaurant whose rate changed would still be one row with all its
     versions added together.
     The rank is filtered in the outer query, because WHERE runs before
     window functions and cannot see rank_in_city inside the same SELECT.
     RANK keeps ties visible. None occurred.
   ===================================================================== */
WITH restaurant_commission AS (
    -- One row per restaurant, delivered 2024 orders only
    SELECT
        restaurant.city,
        restaurant.restaurant_name,
        restaurant.activity_status,
        COUNT(DISTINCT line.order_id)  AS delivered_orders,
        SUM(line.commission_amount)    AS commission_2024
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
),

ranked_restaurant AS (
    -- Every restaurant keeps its row and gains three comparisons
    SELECT
        city,
        restaurant_name,
        activity_status,
        delivered_orders,
        commission_2024,
        RANK() OVER (
            PARTITION BY city
            ORDER BY commission_2024 DESC
        )                                        AS rank_in_city,
        commission_2024 / SUM(commission_2024) OVER (
            PARTITION BY city
        )                                        AS share_of_city,
        LAG(commission_2024) OVER (
            PARTITION BY city
            ORDER BY commission_2024 DESC
        ) - commission_2024                      AS behind_restaurant_above
    FROM restaurant_commission
)

SELECT
    city,
    rank_in_city,
    restaurant_name,
    activity_status,
    delivered_orders,
    ROUND(commission_2024, 2)          AS commission_2024,
    ROUND(100 * share_of_city, 1)      AS pct_of_city_commission,
    ROUND(behind_restaurant_above, 2)  AS behind_restaurant_above
FROM ranked_restaurant
WHERE rank_in_city <= 3
ORDER BY
    city,
    rank_in_city;
-- Screenshot: W2.png
-- Result: 25 rows, the top three restaurants in each of the nine cities
-- (two each in Portland and San Francisco, which have only two).
--
-- The share column shows how unevenly risk is spread. In Seattle, Smoke
-- Stack #3 alone earns 67.7% of the city's commission (1,317.98) and
-- leads the next restaurant by 821.15, so one partner effectively is the
-- Seattle market. San Francisco and Portland are nearly as concentrated,
-- with leaders at 60.0% and 59.4%. Austin is the opposite, because its
-- leader, Spice Route #3, holds only 16.4%, the safest spread in the data.
-- The ranks also show that volume is not what earns commission. In
-- Austin, El Toro #2 delivered 74 orders and ranks below Spice Route #3
-- with 42, and in Boston, Patty Palace #4 delivered 78 orders and still
-- ranks third, below El Toro #4 with 42. Rate band and basket size decide
-- the order. Two of the biggest earners are already gone. El Toro #4,
-- Boston's top earner at 31.5% of the city, and Green Fork, second in
-- Portland at 40.6%, are both Inactive, so those two cities lost a large
-- slice of their 2024 commission base.
-- The gap is NULL on each leader because there is no restaurant above it.


/* =====================================================================
   W3. How many days pass between a customer's consecutive delivered
       orders, does that rhythm differ by loyalty tier, and how many
       customers in each tier have just gone through their longest gap?
   ---------------------------------------------------------------------
   Techniques:  chained CTEs, LAG with DATE_DIFF, ROW_NUMBER
   Why windows: a gap only exists between an order and the one before it
   for the same customer, which is what LAG returns. ROW_NUMBER marks
   each customer's most recent order so its gap can be compared with the
   customer's usual one.
   Choices:
     PARTITION BY customer_id, the natural key, not customer_key. A
     customer who changes tier has two surrogate keys (Type 2), and
     partitioning by the key would cut that customer's history in two.
     loyalty_tier comes from the dim_customer version joined through the
     fact, so it is the tier held when each order was placed. This is the
     question A3 could not answer in Milestone 2.
     order_id breaks ties when a customer ordered twice on one day.
     A customer's first order has no previous order, so its gap is NULL,
     and AVG, MAX and COUNTIF all leave NULL out.
   ===================================================================== */
WITH delivered_order AS (
    -- One row per delivered order, with the tier in force that day
    SELECT
        customer.customer_id,
        customer.loyalty_tier,
        ord.order_id,
        calendar.full_date  AS order_date
    FROM fct_order AS ord
    INNER JOIN dim_customer AS customer
            ON ord.customer_key = customer.customer_key
    INNER JOIN dim_date AS calendar
            ON ord.date_key = calendar.date_key
    INNER JOIN dim_order_profile AS order_profile
            ON ord.order_profile_key = order_profile.order_profile_key
    WHERE order_profile.order_status = 'Delivered'
),

order_gap AS (
    -- Days since the same customer's previous delivered order
    SELECT
        customer_id,
        loyalty_tier,
        order_id,
        order_date,
        DATE_DIFF(
            order_date,
            LAG(order_date) OVER (
                PARTITION BY customer_id
                ORDER BY order_date, order_id
            ),
            DAY
        )                                  AS days_since_previous_order,
        ROW_NUMBER() OVER (
            PARTITION BY customer_id
            ORDER BY order_date DESC, order_id DESC
        )                                  AS recency_rank
    FROM delivered_order
),

customer_rhythm AS (
    -- One row per customer and tier: usual, longest and latest gap
    SELECT
        customer_id,
        loyalty_tier,
        AVG(days_since_previous_order)     AS usual_gap_days,
        MAX(days_since_previous_order)     AS longest_gap_days,
        MAX(CASE
                WHEN recency_rank = 1 THEN days_since_previous_order
            END)                           AS latest_gap_days
    FROM order_gap
    GROUP BY
        customer_id,
        loyalty_tier
)

SELECT
    loyalty_tier,
    COUNT(*)                                        AS customers,
    ROUND(AVG(usual_gap_days), 1)                   AS avg_days_between_orders,
    ROUND(AVG(latest_gap_days), 1)                  AS avg_latest_gap_days,
    COUNTIF(latest_gap_days >= 2 * usual_gap_days)  AS customers_slowing_down,
    COUNTIF(latest_gap_days = longest_gap_days)     AS latest_gap_is_longest_ever
FROM customer_rhythm
GROUP BY loyalty_tier
ORDER BY avg_days_between_orders;
-- Screenshot: W3.png
-- Result: 3 rows, one per loyalty tier, 200 customers in all.
--
-- Bronze customers come back fastest, every 32.5 days on average, Silver
-- every 34.5 and Gold every 35.5. That repeats from a second angle what
-- A3 found in Milestone 2, that Gold customers order least often, and
-- now the tier is the one held on each order date rather than today's.
-- The spread is three days, so the tiers are not rewarding frequency.
-- The more useful columns for marketing are the last two. Across the
-- three tiers, 25 customers have just waited at least twice their usual
-- gap, and 25 are in the longest silence of their history so far. Those
-- are the names to hand to a win back campaign, and they sit evenly
-- across tiers (8, 8 and 9 slowing down), so tier is not a shortcut to
-- finding them.


/* ========================= END OF FILE 2 OF 3 ======================= */
