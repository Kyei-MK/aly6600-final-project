-- ALY6600 Final Project, Milestone 4: queries run live in the recorded presentation
-- Kwaku Kyei Manu
--
-- Run each block on its own in the BigQuery console (highlight it, then Run).
-- Expected results are written above each query so the recording can be checked.

SET @@dataset_project_id = 'project-89403b34-c9a3-4fc8-9d4';
SET @@dataset_id = 'final_project';

-- P1. Milestone 1 lesson: tip is an order value copied onto every line.
-- Expected: line_level_tip 11233.00 on 5,011 rows, true_tip 5831.50 on 2,600 orders.
SELECT
    (SELECT SUM(tip) FROM orders) AS line_level_tip,
    (SELECT COUNT(*) FROM orders) AS source_rows,
    (SELECT SUM(order_tip)
       FROM (SELECT order_id, MAX(tip) AS order_tip FROM orders GROUP BY order_id)) AS true_tip,
    (SELECT COUNT(DISTINCT order_id) FROM orders) AS orders;

-- P2. Milestone 1 lesson: order_status is spelled five ways in the export.
-- Expected: delivered 2801, Delivered 1190, DELIVERED 436, cancelled 348, Cancelled 236.
SELECT order_status, COUNT(*) AS source_rows
FROM orders
GROUP BY order_status
ORDER BY source_rows DESC;

-- P3. Milestone 3: Type 2 history for customer 12, Cole Kim.
-- Expected after the Type 2 demonstration: two rows, Bronze closing 2026-12-13
-- and Silver opening 2026-12-14 and still current.
SELECT customer_id, customer_name, loyalty_tier, effective_date, expiration_date, is_current
FROM dim_customer
WHERE customer_id = 12
ORDER BY effective_date;

-- P4. Past orders keep the tier in force when they were placed.
-- Expected: all 59 of Cole Kim's order lines on the Bronze version.
SELECT customer.loyalty_tier, COUNT(*) AS order_lines
FROM fct_order_line AS fact
JOIN dim_customer AS customer
  ON fact.customer_key = customer.customer_key
WHERE customer.customer_id = 12
GROUP BY customer.loyalty_tier;

-- P5. The KPI band the dashboard must match (same as D1 in the checks file).
-- Expected: 83144.88, 2303, 13764.00, 12.5.
SELECT
    ROUND(SUM(fact.net_sales_amount), 2) AS delivered_net_sales,
    COUNT(DISTINCT fact.order_id) AS delivered_orders,
    ROUND(SUM(fact.commission_amount), 2) AS commission,
    ROUND(100 * SUM(IF(restaurant.activity_status = 'Inactive', fact.commission_amount, 0))
          / SUM(fact.commission_amount), 1) AS pct_commission_from_partners_who_left
FROM fct_order_line AS fact
JOIN dim_order_profile AS profile
  ON fact.order_profile_key = profile.order_profile_key
JOIN dim_restaurant AS restaurant
  ON fact.restaurant_key = restaurant.restaurant_key
WHERE profile.order_status = 'Delivered';
