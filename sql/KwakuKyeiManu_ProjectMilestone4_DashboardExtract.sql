-- ALY6600 Final Project, Milestone 4: dashboard extract
-- One query over the star feeds the Tableau dashboard. Save the result as
-- data/dashboard/metroeats_star.csv (Save Results, CSV local file).
-- Expected: 4,988 rows. Delivered net sales 83,144.88, delivered orders 2,303,
-- delivered commission 13,764.00, 12.5% of it from inactive partners.

SET @@dataset_project_id = 'project-89403b34-c9a3-4fc8-9d4';
SET @@dataset_id = 'final_project';

SELECT
    f.order_line_key,
    f.order_id,
    f.quantity,
    f.gross_sales_amount,
    f.discount_amount,
    f.net_sales_amount,
    f.commission_amount,
    d.full_date,
    d.month_start_date,
    d.month_name,
    d.year_number,
    d.day_name,
    d.day_type,
    d.month_coverage,
    t.hour_24,
    t.hour_label,
    t.day_part,
    t.demand_period,
    r.restaurant_name,
    r.city,
    r.state,
    r.cuisine,
    r.commission_rate,
    r.activity_status,
    p.order_status,
    p.payment_method_label
FROM fct_order_line AS f
JOIN dim_date AS d
  ON f.date_key = d.date_key
JOIN dim_time_of_day AS t
  ON f.time_of_day_key = t.time_of_day_key
JOIN dim_restaurant AS r
  ON f.restaurant_key = r.restaurant_key
JOIN dim_order_profile AS p
  ON f.order_profile_key = p.order_profile_key
ORDER BY d.full_date, f.order_id;
