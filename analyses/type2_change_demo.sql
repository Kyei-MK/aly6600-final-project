-- Type 2 demonstration, run by hand in the BigQuery console (not by dbt).
-- dbt compiles files in analyses/ but never runs them.
--
-- A snapshot taken once, on static data, holds one row per key and no
-- history. To show Type 2 working, one source value is changed on purpose
-- and dbt snapshot is run again.
--
-- Scenario: Cole Kim (customer 12) is the busiest single customer, with 28
-- orders. MetroEats upgrades him from Bronze to Silver. His 28 past orders
-- were placed as a Bronze customer and must stay Bronze in every report.
--
-- Order of steps
--   1. First full build: dbt run --select staging intermediate,
--      dbt snapshot, dbt run           first version of every customer
--   2. Query A below                    screenshot: before
--   3. The UPDATE below                 the source system records the upgrade
--   4. dbt snapshot, dbt run            closes the Bronze row, opens Silver
--   5. Queries A and B below            screenshots: after

SET @@dataset_project_id = 'project-89403b34-c9a3-4fc8-9d4';
SET @@dataset_id = 'final_project';

-- Query A. Cole Kim's rows in the snapshot and in the dimension.
SELECT
    customer_id,
    loyalty_tier,
    dbt_valid_from,
    dbt_valid_to
FROM snap_customers
WHERE customer_id = 12
ORDER BY dbt_valid_from;

SELECT
    customer_key,
    customer_id,
    customer_name,
    city,
    loyalty_tier,
    version_number,
    effective_date,
    expiration_date,
    is_current
FROM dim_customer
WHERE customer_id = 12
ORDER BY version_number;

-- The change in the source. One row, addressed by its key.
UPDATE customers
SET loyalty_tier = 'Silver'
WHERE customer_id = 12;

-- Query B. Which version do Cole Kim's order lines point at?
SELECT
    customer.customer_key,
    customer.loyalty_tier,
    COUNT(*)                      AS order_lines,
    COUNT(DISTINCT line.order_id) AS orders
FROM fct_order_line AS line
INNER JOIN dim_customer AS customer
        ON line.customer_key = customer.customer_key
WHERE customer.customer_id = 12
GROUP BY
    customer.customer_key,
    customer.loyalty_tier;
