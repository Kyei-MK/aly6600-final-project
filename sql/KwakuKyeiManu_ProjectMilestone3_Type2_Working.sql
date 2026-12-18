/* =====================================================================
   ALY6600 Data Warehousing & Querying
   Final Project: Milestone 3
   Student : KWAKU KYEI MANU | NUID: 003157313
   Date : Monday, December 14, 2026
   FILE 3 OF 3: TYPE 2 WORKING (SNAPSHOT DEMONSTRATION)
   =====================================================================

   What this file shows
     A snapshot taken once, on static data, holds one row per key and no
     history. To show Type 2 working, one source value is changed on
     purpose and dbt snapshot is run again. Query ids run T1 to T4. The
     same statements are kept in the dbt repository as
     analyses/type2_change_demo.sql, where dbt compiles them but never
     runs them, so they are run here by hand in the BigQuery console.
     In that file Query A holds T1 and T2, and Query B is T4.

   Scenario
     Cole Kim (customer 12) is the busiest single customer, with 59 order
     lines on 28 delivered orders. MetroEats upgrades him from Bronze to
     Silver. His 28 past orders were placed as a Bronze customer and must
     stay Bronze in every report.

   Order of steps and screenshots
     1. First full build in dbt Studio: dbt run --select staging
        intermediate, then dbt snapshot, dbt run
     2. T1 and T2 before the change        Type2_before_a.png, Type2_before_b.png
     3. T3, the UPDATE                     the source records the upgrade
     4. dbt snapshot, then dbt run         closes Bronze, opens Silver
     5. T1, T2 and T4 after the change     Type2_after_a.png, Type2_after_b.png,
                                           Type2_after_c.png
   Snapshot times are UTC, which is how dbt records them.
   ===================================================================== */


/* =====================================================================
   SETUP  Default project and dataset (Session Mode ON)
   ===================================================================== */
SET @@dataset_project_id = 'project-89403b34-c9a3-4fc8-9d4';
SET @@dataset_id = 'final_project';


/* =====================================================================
   T1. Cole Kim's rows in the snapshot
   ---------------------------------------------------------------------
   dbt_valid_to is NULL on the open version. A closed version carries the
   moment the snapshot saw the change.
   ===================================================================== */
SELECT
    customer_id,
    loyalty_tier,
    dbt_valid_from,
    dbt_valid_to
FROM snap_customers
WHERE customer_id = 12
ORDER BY dbt_valid_from;
-- Screenshot (before): Type2_before_a.png
-- Result: 1 row. 12 | Bronze | 2026-12-14 03:35:53 UTC | NULL
-- Screenshot (after): Type2_after_a.png
-- Result: 2 rows.
--   12 | Bronze | 2026-12-14 03:35:53 UTC | 2026-12-14 05:13:02 UTC
--   12 | Silver | 2026-12-14 05:13:02 UTC | NULL


/* =====================================================================
   T2. Cole Kim's rows in dim_customer
   ---------------------------------------------------------------------
   The first version opens on 1900-01-01 so every historical order finds
   it. A closed version ends the day before the next one starts.
   ===================================================================== */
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
-- Screenshot (before): Type2_before_b.png
-- Result: 1 row.
--   -8531866579113423204 | 12 | Cole Kim | Boston | Bronze | 1 |
--   1900-01-01 | 9999-12-31 | Y
-- Screenshot (after): Type2_after_b.png
-- Result: 2 rows.
--   -8531866579113423204 | 12 | Cole Kim | Boston | Bronze | 1 |
--   1900-01-01 | 2026-12-13 | N
--   -3490091095952664421 | 12 | Cole Kim | Boston | Silver | 2 |
--   2026-12-14 | 9999-12-31 | Y
-- The Bronze key did not change, because the key is built from
-- customer_id and version_number, and version 1 still exists.


/* =====================================================================
   T3. The change in the source. One row, addressed by its key.
   ---------------------------------------------------------------------
   Run once, then dbt snapshot and dbt run in dbt Studio.
   ===================================================================== */
UPDATE customers
SET loyalty_tier = 'Silver'
WHERE customer_id = 12;
-- Result: This statement modified 1 row in customers. (no screenshot)


/* =====================================================================
   T4. Which version do Cole Kim's order lines point at?
   ---------------------------------------------------------------------
   fct_order_line matches each line to the version that was true on its
   order date. All of his orders fall between January 2024 and February
   2025, long before the change.
   ===================================================================== */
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
-- Screenshot (after): Type2_after_c.png
-- Result: 1 row. -8531866579113423204 | Bronze | 59 order lines | 28 orders
-- Every past line stayed on the Bronze version. The Silver key has no
-- fact rows yet, and his next order will land on it by itself.

/* ========================= END OF FILE 3 OF 3 ======================= */
