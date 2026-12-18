/* =====================================================================
   ALY6600 Data Warehousing & Querying
   Final Project: Milestone 3
   Student : KWAKU KYEI MANU | NUID: 003157313
   Date : Monday, December 14, 2026 (revised Friday, December 18, 2026)
   FILE 1 OF 3: STAR SCHEMA DDL
   =====================================================================

   What this file does
     Writes the physical design of the MetroEats star schema as CREATE
     TABLE statements: seven dimensions and two facts, with surrogate keys,
     natural keys, data types, NOT NULL constraints, primary and foreign
     keys, and the SCD administrative columns on the two Type 2
     dimensions. Query ids run DDL0 to DDL11. The two result
     screenshots are named after their query id (DDL10.png, DDL11.png).

   Where the tables go
     The populated star is built by dbt into final_project (fct_ and dim_
     tables). This file creates the same tables, empty, in a dataset of
     their own, metroeats_star, so running it can never overwrite what dbt
     built. DDL11 then compares the two column by column, which proves the
     DDL and the dbt models describe one design.

   Design rules carried into the DDL
     Surrogate keys are INT64. In the dbt build they come from
       FARM_FINGERPRINT, which gives the same key on every rebuild.
     date_key is the date written as YYYYMMDD, and time_of_day_key is the
       hour 0 to 23. Both are readable on purpose: a day and an hour never
       change meaning.
     Money is NUMERIC, so cents stay exact when thousands of rows are
       added (the same choice as my Milestone 1 load).
     Keys are declared NOT ENFORCED. BigQuery records them for the query
       planner and for BI tools but does not police them (Google Cloud,
       n.d.), so the dbt tests do the policing.
     The 9999-12-31 expiration date and the 'Y' current flag are declared
       below as column defaults, which BigQuery DDL supports. dbt still sets
       them itself inside dim_customer.sql and dim_restaurant.sql, because
       dbt builds those tables with CREATE TABLE AS SELECT, and a CTAS
       never uses column defaults. (Corrected in Milestone 4 after my
       Milestone 3 note wrongly said BigQuery had no such default.)

   Conventions (same as Milestones 1 and 2)
     Keywords in UPPERCASE, names in lowercase, one column per line.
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


/* =====================================================================
   DDL0. A dataset of its own for the DDL, and a clean start.
   Facts are dropped before dimensions because the facts hold the
   foreign keys that point at the dimensions.
   ===================================================================== */
CREATE SCHEMA IF NOT EXISTS metroeats_star;

DROP TABLE IF EXISTS metroeats_star.fct_order_line;
DROP TABLE IF EXISTS metroeats_star.fct_order;
DROP TABLE IF EXISTS metroeats_star.dim_customer;
DROP TABLE IF EXISTS metroeats_star.dim_restaurant;
DROP TABLE IF EXISTS metroeats_star.dim_menu_item;
DROP TABLE IF EXISTS metroeats_star.dim_driver;
DROP TABLE IF EXISTS metroeats_star.dim_date;
DROP TABLE IF EXISTS metroeats_star.dim_time_of_day;
DROP TABLE IF EXISTS metroeats_star.dim_order_profile;


/* =====================================================================
   DIMENSIONS
   ===================================================================== */

-- ---------------------------------------------------------------------
-- DDL1. dim_customer  (who)   SCD Type 2 on zip, city, state, loyalty_tier
-- ---------------------------------------------------------------------
-- One row per version of a customer. customer_id is the natural key and
-- repeats across versions, so it cannot be the primary key.
CREATE TABLE metroeats_star.dim_customer (
    customer_key      INT64    NOT NULL,   -- surrogate key, one per version
    customer_id       INT64    NOT NULL,   -- natural key from the source
    customer_name     STRING   NOT NULL,   -- Type 1
    email_address     STRING   NOT NULL,   -- Type 1, 'Not provided' when missing
    phone_number      STRING   NOT NULL,   -- Type 1, 'Not provided' when missing
    zip               STRING   NOT NULL,   -- Type 2, STRING keeps 02108
    city              STRING   NOT NULL,   -- Type 2
    state             STRING   NOT NULL,   -- Type 2
    loyalty_tier      STRING   NOT NULL,   -- Type 2
    signup_date       DATE     NOT NULL,   -- Type 0
    version_number    INT64    NOT NULL,   -- SCD admin: 1 for the first version
    effective_date    DATE     NOT NULL,   -- SCD admin: first day this version is true
    expiration_date   DATE     DEFAULT DATE '9999-12-31' NOT NULL,  -- SCD admin: last day
    is_current        STRING   DEFAULT 'Y' NOT NULL,                -- SCD admin: 'Y' or 'N'
    PRIMARY KEY (customer_key) NOT ENFORCED
)
OPTIONS (description = 'Customer dimension. One row per customer version, Type 2 on address and tier.');

-- ---------------------------------------------------------------------
-- DDL2. dim_restaurant  (where the food came from)   Type 2 on commission_rate
-- ---------------------------------------------------------------------
-- The location -> chain -> cuisine hierarchy is flattened into this one
-- table instead of a separate chain table (no snowflake).
CREATE TABLE metroeats_star.dim_restaurant (
    restaurant_key    INT64    NOT NULL,   -- surrogate key, one per version
    restaurant_id     INT64    NOT NULL,   -- natural key from the source
    restaurant_name   STRING   NOT NULL,   -- Type 1
    chain_name        STRING   NOT NULL,   -- Type 1, split out of the name
    location_label    STRING   NOT NULL,   -- Type 1, 'Location #3' or 'Original location'
    cuisine           STRING   NOT NULL,   -- Type 1
    city              STRING   NOT NULL,   -- Type 1
    state             STRING   NOT NULL,   -- Type 1
    commission_rate   NUMERIC  NOT NULL,   -- Type 2, a fraction such as 0.15
    activity_status   STRING   NOT NULL,   -- Type 1, 'Active' or 'Inactive'
    version_number    INT64    NOT NULL,   -- SCD admin
    effective_date    DATE     NOT NULL,   -- SCD admin
    expiration_date   DATE     DEFAULT DATE '9999-12-31' NOT NULL,  -- SCD admin
    is_current        STRING   DEFAULT 'Y' NOT NULL,                -- SCD admin
    PRIMARY KEY (restaurant_key) NOT ENFORCED
)
OPTIONS (description = 'Restaurant dimension. One row per restaurant version, Type 2 on commission_rate.');

-- ---------------------------------------------------------------------
-- DDL3. dim_menu_item  (what was ordered)   all Type 1
-- ---------------------------------------------------------------------
CREATE TABLE metroeats_star.dim_menu_item (
    menu_item_key       INT64    NOT NULL,  -- surrogate key
    item_id             INT64    NOT NULL,  -- natural key
    item_name           STRING   NOT NULL,
    item_label          STRING   NOT NULL,  -- category and id, e.g. 'Dessert 187'
    item_category       STRING   NOT NULL,
    current_menu_price  NUMERIC  NOT NULL,  -- today's price, not the price paid
    price_band          STRING   NOT NULL,
    restaurant_name     STRING,             -- flattened from the owning restaurant
    cuisine             STRING,             -- flattened from the owning restaurant
    PRIMARY KEY (menu_item_key) NOT ENFORCED
)
OPTIONS (description = 'Menu item dimension. One row per item, built from menu_items so unordered items exist.');

-- ---------------------------------------------------------------------
-- DDL4. dim_driver  (who delivered)   Type 1, hire_date Type 0
-- ---------------------------------------------------------------------
CREATE TABLE metroeats_star.dim_driver (
    driver_key         INT64   NOT NULL,   -- surrogate key
    driver_id          INT64   NOT NULL,   -- natural key
    driver_name        STRING  NOT NULL,
    vehicle_type       STRING  NOT NULL,
    region             STRING  NOT NULL,   -- dispatch label, not geography (D4)
    operating_city     STRING  NOT NULL,   -- derived from deliveries (D5)
    hire_date          DATE    NOT NULL,   -- Type 0
    employment_status  STRING  NOT NULL,
    PRIMARY KEY (driver_key) NOT ENFORCED
)
OPTIONS (description = 'Driver dimension. One row per driver.');

-- ---------------------------------------------------------------------
-- DDL5. dim_date  (when, by day)
-- ---------------------------------------------------------------------
CREATE TABLE metroeats_star.dim_date (
    date_key            INT64   NOT NULL,  -- YYYYMMDD
    full_date           DATE    NOT NULL,
    day_name            STRING  NOT NULL,
    day_of_week_number  INT64   NOT NULL,  -- 1 = Sunday, 7 = Saturday
    day_type            STRING  NOT NULL,  -- 'Weekday' or 'Weekend'
    month_number        INT64   NOT NULL,
    month_name          STRING  NOT NULL,
    month_start_date    DATE    NOT NULL,
    quarter_number      INT64   NOT NULL,
    year_number         INT64   NOT NULL,
    month_coverage      STRING  NOT NULL,  -- 'Full month', 'Partial month', 'No data yet'
    PRIMARY KEY (date_key) NOT ENFORCED
)
OPTIONS (description = 'Calendar dimension. One row per day.');

-- ---------------------------------------------------------------------
-- DDL6. dim_time_of_day  (when, by hour)
-- ---------------------------------------------------------------------
CREATE TABLE metroeats_star.dim_time_of_day (
    time_of_day_key  INT64   NOT NULL,     -- the hour, 0 to 23
    hour_24          INT64   NOT NULL,
    hour_label       STRING  NOT NULL,     -- '18:00 to 18:59'
    day_part         STRING  NOT NULL,     -- Night, Morning, Lunch, Afternoon, Dinner, Late evening
    demand_period    STRING  NOT NULL,     -- 'Meal peak' or 'Off peak'
    PRIMARY KEY (time_of_day_key) NOT ENFORCED
)
OPTIONS (description = 'Time of day dimension. One row per hour.');

-- ---------------------------------------------------------------------
-- DDL7. dim_order_profile  (how paid, how it ended)   junk dimension
-- ---------------------------------------------------------------------
CREATE TABLE metroeats_star.dim_order_profile (
    order_profile_key     INT64   NOT NULL,  -- surrogate key
    payment_method        STRING  NOT NULL,  -- apple_pay, card, paypal
    payment_method_label  STRING  NOT NULL,  -- Apple Pay, Card, PayPal
    payment_type          STRING  NOT NULL,  -- 'Digital wallet' or 'Card'
    order_status          STRING  NOT NULL,  -- 'Delivered' or 'Cancelled'
    revenue_treatment     STRING  NOT NULL,  -- 'Counts toward sales' or 'Excluded from sales'
    PRIMARY KEY (order_profile_key) NOT ENFORCED
)
OPTIONS (description = 'Junk dimension. One row per payment method and order status pair.');


/* =====================================================================
   FACTS
   ===================================================================== */

-- ---------------------------------------------------------------------
-- DDL8. fct_order_line  (the central fact)
-- Grain: one row per menu item on a customer's order.
-- ---------------------------------------------------------------------
-- order_id is a degenerate dimension (DD): it groups lines into orders
-- and has no table of its own. quantity, gross, net and discount may be
-- NULL on purpose: NULL quantity marks the 99 placeholder and NULL
-- discount means "not recorded" (Table 11 of my Milestone 1 report).
CREATE TABLE metroeats_star.fct_order_line (
    order_line_key      INT64    NOT NULL,  -- surrogate key of the line
    order_id            INT64    NOT NULL,  -- DD, degenerate dimension
    date_key            INT64    NOT NULL,  -- FK dim_date
    time_of_day_key     INT64    NOT NULL,  -- FK dim_time_of_day
    customer_key        INT64    NOT NULL,  -- FK dim_customer (version in force)
    restaurant_key      INT64    NOT NULL,  -- FK dim_restaurant (version in force)
    menu_item_key       INT64    NOT NULL,  -- FK dim_menu_item
    driver_key          INT64    NOT NULL,  -- FK dim_driver
    order_profile_key   INT64    NOT NULL,  -- FK dim_order_profile
    quantity            INT64,              -- additive
    unit_price          NUMERIC  NOT NULL,  -- non additive
    gross_sales_amount  NUMERIC,            -- additive
    discount_amount     NUMERIC,            -- additive
    net_sales_amount    NUMERIC,            -- additive
    commission_amount   NUMERIC,            -- additive
    PRIMARY KEY (order_line_key) NOT ENFORCED,
    FOREIGN KEY (date_key)          REFERENCES metroeats_star.dim_date (date_key) NOT ENFORCED,
    FOREIGN KEY (time_of_day_key)   REFERENCES metroeats_star.dim_time_of_day (time_of_day_key) NOT ENFORCED,
    FOREIGN KEY (customer_key)      REFERENCES metroeats_star.dim_customer (customer_key) NOT ENFORCED,
    FOREIGN KEY (restaurant_key)    REFERENCES metroeats_star.dim_restaurant (restaurant_key) NOT ENFORCED,
    FOREIGN KEY (menu_item_key)     REFERENCES metroeats_star.dim_menu_item (menu_item_key) NOT ENFORCED,
    FOREIGN KEY (driver_key)        REFERENCES metroeats_star.dim_driver (driver_key) NOT ENFORCED,
    FOREIGN KEY (order_profile_key) REFERENCES metroeats_star.dim_order_profile (order_profile_key) NOT ENFORCED
)
CLUSTER BY date_key, restaurant_key
OPTIONS (description = 'Order line fact. One row per menu item on a customer order.');

-- ---------------------------------------------------------------------
-- DDL9. fct_order  (companion fact)
-- Grain: one row per customer order.
-- ---------------------------------------------------------------------
-- Holds tip, which belongs to the order and would be counted once per
-- item if it sat on the line (O12, O13).
CREATE TABLE metroeats_star.fct_order (
    order_id            INT64    NOT NULL,  -- primary key and DD
    date_key            INT64    NOT NULL,  -- FK dim_date
    time_of_day_key     INT64    NOT NULL,  -- FK dim_time_of_day
    customer_key        INT64    NOT NULL,  -- FK dim_customer
    restaurant_key      INT64    NOT NULL,  -- FK dim_restaurant
    driver_key          INT64    NOT NULL,  -- FK dim_driver
    order_profile_key   INT64    NOT NULL,  -- FK dim_order_profile
    tip_amount          NUMERIC,            -- additive across orders, NULL = not recorded
    line_count          INT64    NOT NULL,  -- additive
    units_ordered       INT64,              -- additive
    basket_amount       NUMERIC,            -- additive across orders
    PRIMARY KEY (order_id) NOT ENFORCED,
    FOREIGN KEY (date_key)          REFERENCES metroeats_star.dim_date (date_key) NOT ENFORCED,
    FOREIGN KEY (time_of_day_key)   REFERENCES metroeats_star.dim_time_of_day (time_of_day_key) NOT ENFORCED,
    FOREIGN KEY (customer_key)      REFERENCES metroeats_star.dim_customer (customer_key) NOT ENFORCED,
    FOREIGN KEY (restaurant_key)    REFERENCES metroeats_star.dim_restaurant (restaurant_key) NOT ENFORCED,
    FOREIGN KEY (driver_key)        REFERENCES metroeats_star.dim_driver (driver_key) NOT ENFORCED,
    FOREIGN KEY (order_profile_key) REFERENCES metroeats_star.dim_order_profile (order_profile_key) NOT ENFORCED
)
CLUSTER BY date_key, customer_key
OPTIONS (description = 'Order fact. One row per customer order, holds tip.');


/* =====================================================================
   CHECKS
   ===================================================================== */

-- DDL10. Did all nine tables get created, with the expected column counts?
SELECT
    table_name,
    COUNT(*) AS columns_declared
FROM metroeats_star.INFORMATION_SCHEMA.COLUMNS
GROUP BY table_name
ORDER BY table_name;
-- Screenshot: DDL10.png
-- Result: 9 tables. dim_customer 14 | dim_date 11 | dim_driver 8 |
-- dim_menu_item 9 | dim_order_profile 6 | dim_restaurant 14 |
-- dim_time_of_day 5 | fct_order 11 | fct_order_line 15 columns, which is
-- every column drawn in the ERD (Figures 1 and 2 of the report).

-- DDL11. Does the DDL match what dbt built in final_project?
-- FULL OUTER JOIN keeps a column that exists on only one side, so a
-- missing column shows up as well as a column with a different type.
-- Run after dbt run. An empty result means the design and the build agree.
WITH ddl_column AS (
    SELECT
        table_name,
        column_name,
        data_type
    FROM metroeats_star.INFORMATION_SCHEMA.COLUMNS
),

built_column AS (
    SELECT
        table_name,
        column_name,
        data_type
    FROM final_project.INFORMATION_SCHEMA.COLUMNS
    WHERE table_name IN ('dim_customer', 'dim_restaurant', 'dim_menu_item', 'dim_driver',
                         'dim_date', 'dim_time_of_day', 'dim_order_profile',
                         'fct_order_line', 'fct_order')
)

SELECT
    COALESCE(ddl_column.table_name, built_column.table_name)    AS table_name,
    COALESCE(ddl_column.column_name, built_column.column_name)  AS column_name,
    ddl_column.data_type                                        AS ddl_type,
    built_column.data_type                                      AS dbt_type
FROM ddl_column
FULL OUTER JOIN built_column
             ON ddl_column.table_name = built_column.table_name
            AND ddl_column.column_name = built_column.column_name
WHERE ddl_column.data_type IS DISTINCT FROM built_column.data_type
ORDER BY
    table_name,
    column_name;
-- Screenshot: DDL11.png
-- Result: "There is no data to display." No column is missing on either
-- side and no type differs, so the DDL and the dbt build in final_project
-- describe one design.


/* =====================================================================
   References
     Google Cloud. (n.d.). Use primary and foreign keys. BigQuery
         documentation. Retrieved December 14, 2026, from
         https://cloud.google.com/bigquery/docs/primary-foreign-keys
   ===================================================================== */

/* ========================= END OF FILE 1 OF 3 ======================= */
