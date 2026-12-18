# MetroEats Star Schema and Analytics Pipeline

**ALY 6600 Data Warehousing & Querying, Final Project (Milestone 4 capstone)**
Kwaku Kyei Manu, Northeastern University, Fall 2026

This repository turns a messy food delivery export into a tested star schema in BigQuery and a Tableau dashboard that reads it. Everything a new team member needs is here: the raw data, the dbt project that builds the warehouse, the SQL I used to check it, and the steps to run it from nothing.

**Dashboard:** TABLEAU_PUBLIC_LINK
**Repository:** https://github.com/Kyei-MK/aly6600-final-project

---

## Contents

1. [Project overview](#1-project-overview)
2. [Data sources](#2-data-sources)
3. [The dimensional model](#3-the-dimensional-model)
4. [SCD decisions](#4-scd-decisions)
5. [The dbt pipeline and DAG](#5-the-dbt-pipeline-and-dag)
6. [Testing strategy](#6-testing-strategy)
7. [The dashboard](#7-the-dashboard)
8. [Assumptions and limitations](#8-assumptions-and-limitations)
9. [Setup instructions](#9-setup-instructions)
10. [What changed after instructor feedback](#10-what-changed-after-instructor-feedback)
11. [Repository map](#11-repository-map)
12. [References](#12-references)

---

## 1. Project overview

MetroEats is a food delivery marketplace that connects customers with local restaurants through delivery drivers. The company exported five tables from its ordering system, and the brief was to turn them into something a manager could trust and act on.

The project ran in four milestones, and each one changed what I believed about the data.

| Milestone | What I did | What it taught me |
|---|---|---|
| 1 | Profiled all five tables and normalized `orders` to 3NF | The export mixes two grains in one row. Tip is an order value copied onto every line, so `SUM(tip)` reported almost double the real 5,831.50 |
| 2 | Built the 3NF tables with CTAS and asked the same questions of the flat and the 3NF shapes | Grain decides whether an answer is right far more than the number of joins does |
| 3 | Designed a Kimball star schema and built it with dbt, with Type 2 history and 67 tests | A star gives the short queries of a flat table and the correctness of 3NF, as long as the grain is declared first |
| 4 | Fixed the issues my instructor raised, connected Tableau to the star and documented the whole pipeline | The cleaning rule I trusted for three milestones was throwing real sales away |

The business process modeled is **customer food ordering**, the moment a customer checks out with one restaurant and the order goes to a driver. Every question in this project, from monthly sales to commission by partner to busy hours, measures that one event from a different side.

---

## 2. Data sources

Five CSV files, kept unchanged in `data/raw/`, were loaded into the BigQuery dataset `final_project` in project `project-89403b34-c9a3-4fc8-9d4`. The schema was typed by hand rather than auto detected, so zip codes stay text (Boston keeps 02108), money stays exact as NUMERIC, and `order_datetime` is a DATETIME because the export carries no time zone.

| Table | One row is | Rows | Key | What profiling found |
|---|---|---|---|---|
| `orders` | one item on one order | 5,011 | (order_id, item_id), broken by 23 repeated pairs | quantity 99 used as a placeholder on 62 rows, case variants in three columns, tip repeated on every line, one customer placed in two cities |
| `customers` | one customer | 200 | customer_id | 20 missing emails, 41 missing phones, loyalty tier stored with no date |
| `restaurants` | one restaurant | 42 | restaurant_id | ids 41 and 42 repeat ids 1 and 2, commission rate and active flag stored with no date |
| `menu_items` | one menu item | 214 | item_id | every name is just "Item" and the id, and Item 51 has never been ordered |
| `drivers` | one driver | 30 | driver_id | region is not geography, and every driver works in exactly one city |

The data covers 1 January 2024 to 4 February 2025. February 2025 holds only four days, so every monthly trend in this project leaves it out.

The contact details are masked test data (every email ends in example.com and every phone uses the 555 exchange), so the files are safe to keep in a course repository.

---

## 3. The dimensional model

I followed the four Kimball steps in order, because each decision depends on the one before it (Kimball & Ross, 2013).

**Business process.** Customer food ordering.

**Grain.** One row in `fct_order_line` is one menu item on one customer order, as the order was placed. That is the most detailed event the export records, so every coarser question can still be answered by adding rows up.

**The tip problem.** A tip belongs to the whole order. Put on the line, it is counted once per item. Allocating it across lines would need a rule MetroEats never gave me, so the design has a small companion fact, `fct_order`, at one row per order. It shares every dimension except the menu item.

![Star schema ERD for fct_order_line](docs/images/erd_fct_order_line.png)

![Companion fact fct_order on the same dimensions](docs/images/erd_fct_order.png)

### Facts

| Fact | Table | Additivity | Why |
|---|---|---|---|
| `quantity` | fct_order_line | additive | units on the line, NULL where the source wrote the placeholder 99 |
| `unit_price` | fct_order_line | non additive | a price paid, averaged or multiplied but never summed |
| `gross_sales_amount` | fct_order_line | additive | unit_price x quantity |
| `discount_amount` | fct_order_line | additive | NULL means not recorded, which is different from zero |
| `net_sales_amount` | fct_order_line | additive | gross minus discount, reading a missing discount as none |
| `commission_amount` | fct_order_line | additive | gross x the commission rate in force on the order date |
| `tip_amount` | fct_order | additive across orders | one value per order, NULL on 460 orders |
| `line_count`, `units_ordered`, `basket_amount` | fct_order | additive | the order's lines summed, kept equal to the line fact by a test |

`order_id` sits on both facts as a degenerate dimension. It groups lines into orders and has no attributes left to give it a table of its own.

### Dimensions

| Dimension | Gives the fact | Rows | Built from |
|---|---|---|---|
| `dim_customer` | who ordered, where they lived and their tier at the time | 200 on a fresh load, 201 in my build after the Type 2 demonstration | `customers` through `snap_customers` |
| `dim_restaurant` | where the food came from, the chain, the cuisine and the commission terms | 40 | `restaurants` through `int_restaurants` and `snap_restaurants` |
| `dim_menu_item` | what was ordered | 214 | `menu_items`, so Item 51 exists even with no orders |
| `dim_driver` | who delivered, with the city worked out from deliveries | 30 | `drivers` and `int_driver_city` |
| `dim_date` | when by day, with a flag for full and partial months | 731 | generated for 2024 and 2025 |
| `dim_time_of_day` | when by hour, with meal periods | 24 | generated |
| `dim_order_profile` | how the order was paid and whether it counts as revenue | 6 | a junk dimension of status and payment pairs |

All dimensions are flat. The restaurant name hid a hierarchy of location to chain to cuisine, and I folded it into `chain_name` and `location_label` instead of adding a snowflake table.

---

## 4. SCD decisions

I chose a type for each attribute rather than for each table, by asking whether anyone would ever need to know what the value used to be.

| Dimension | Attribute | Type | Reason |
|---|---|---|---|
| dim_customer | `zip`, `city`, `state` | **Type 2** | if a customer moves, their past orders must stay in the old city or revenue by city quietly changes |
| dim_customer | `loyalty_tier` | **Type 2** | an upgrade must not move a year of Bronze spending into Silver, which is exactly what my Milestone 2 tier comparison could not avoid |
| dim_restaurant | `commission_rate` | **Type 2** | commission is money MetroEats earned, so past orders must keep the rate actually charged |
| dim_customer | `customer_name`, `email_address`, `phone_number` | Type 1 | corrections and contact details are only useful in their current form |
| dim_restaurant | names, `cuisine`, `city`, `state`, `activity_status` | Type 1 | changes here are corrections, and an order already proves the restaurant was trading that day |
| dim_menu_item | all attributes | Type 1 | names are placeholders, and the price actually paid lives on the fact |
| dim_driver | all attributes except `hire_date` | Type 1 | corrections, with no delivery times in the data for a vehicle change to explain |
| dim_customer, dim_driver | `signup_date`, `hire_date` | Type 0 | dates that should never change |
| dim_date, dim_time_of_day, dim_order_profile | all attributes | Type 0 | a day, an hour and a definition never change meaning |

**How Type 2 is built.** Neither source table has an `updated_at` column, so both snapshots use the dbt check strategy and compare the watched columns on each run (dbt Labs, n.d.-b). The first version of each key opens on 1900-01-01 so that every historical order finds it, a later version opens on the day the snapshot saw it, and the version before closes the day before. An open version ends on 9999-12-31 rather than NULL, because a BETWEEN against NULL is never true. Each surrogate key is `FARM_FINGERPRINT` of the natural key and the version number, so keys are stable across rebuilds.

**Proof that it works.** Customer 12, Cole Kim, was upgraded from Bronze to Silver with one UPDATE and a second snapshot. `dim_customer` now holds two versions of him, Bronze closing on 2026-12-13 and Silver opening on 2026-12-14, and all 59 of his past order lines still point at the Bronze key. The queries are in `analyses/type2_change_demo.sql` and `sql/KwakuKyeiManu_ProjectMilestone3_Type2_Working.sql`.

---

## 5. The dbt pipeline and DAG

Each layer has one job, because a layer that does a little of everything is where a cleaning rule gets applied twice or forgotten.

| Layer | Models | Built as | Its one job |
|---|---|---|---|
| Staging | `stg_orders`, `stg_customers`, `stg_restaurants`, `stg_menu_items`, `stg_drivers` | views | clean, rename and cast one source table through `source()`, removing no rows |
| Intermediate | `int_order_lines`, `int_orders`, `int_restaurants`, `int_driver_city` | views | combine repeated keys, collapse lines to orders, remove duplicate restaurants, derive each driver's city |
| Snapshots | `snap_customers`, `snap_restaurants` | snapshot tables | keep Type 2 history |
| Marts | `fct_order_line`, `fct_order` and seven `dim_` models | tables | add surrogate keys, effective dates and labels, and join facts to dimensions |

`source()` appears only in staging, and every other model uses `ref()`, so the lineage reads in one direction from raw table to mart.

![dbt lineage graph from source to mart](docs/images/dag.png)

**Key cleaning rules and where they live**

| Rule | Model |
|---|---|
| quantity 99 becomes NULL, so a placeholder can never reach a sum | stg_orders |
| order_status and payment_method written one way (INITCAP, LOWER) | stg_orders |
| rows identical after cleaning kept once, and the 20 repeated items that differ added together | int_order_lines |
| tip read once per order | int_orders |
| restaurant ids 41 and 42 removed, name split into chain and location | int_restaurants |
| item category taken from menu_items, never from the 15 spellings in orders | dim_menu_item |

**Run order.** The snapshots read staging and intermediate views, and two dimensions read the snapshots, so a fresh build runs in this order.

```bash
dbt debug
dbt run --select staging intermediate
dbt snapshot
dbt run
dbt test
```

`dbt build` also works and works out the order by itself. A full run builds 18 models (5 staging views, 4 intermediate views, 9 mart tables) and 2 snapshots.

| Object | Rows |
|---|---|
| fct_order_line | 4,988 |
| fct_order | 2,600 |
| dim_customer | 200 (201 after the Type 2 demonstration) |
| dim_restaurant | 40 |
| dim_menu_item | 214 |
| dim_driver | 30 |
| dim_date | 731 |
| dim_time_of_day | 24 |
| dim_order_profile | 6 |

**Reconciliation.** Delivered gross sales come to 87,565.88, tips to 5,831.50 with 460 orders not recorded, and 61 lines carry a NULL quantity. Smoke Stack #3 earned 1,317.98 of 2024 commission.

---

## 6. Testing strategy

A test here is a profiling check written once and run on every build, so a problem I found by hand stops the pipeline instead of reaching a dashboard. I put the tests where this pipeline can give a wrong number without raising an error.

| Test type | Count | Where |
|---|---|---|
| unique | 15 | every surrogate key, the grain key of each fact, natural keys in staging |
| not_null | 27 | every fact foreign key, every primary key, order_id at each layer |
| accepted_values | 12 | order_status, payment_method, quantity, loyalty_tier, is_current, item_category, cuisine, month_coverage |
| relationships | 8 | every foreign key on fct_order_line, and customer_key on fct_order |
| custom SQL (`tests/`) | 5 | fan out, one open Type 2 version per key, positive amounts, basket equals lines, items belong to the order's restaurant |
| **Total** | **67** | all passing |

![dbt test results](docs/images/dbt_test.png)

Every generic test is annotated in its YAML description with the downstream consequence of a failure, not a restatement of what the test does. A few that guard the most fragile points:

- **`fct_order_line.order_line_key` unique.** A duplicate means an item sits on two rows, so every report by item double counts it.
- **`fct_order_line.restaurant_key` not_null.** Commission is priced through this join. It is also the real guard against a restaurant entered twice, because `int_restaurants` keeps one id per name and any orders on the dropped id would find no restaurant here.
- **`fct_order.order_id` unique.** Tip is summed from this table, so a duplicated order would overstate tips the way line level summing did in Milestone 1.
- **`assert_fct_order_line_no_fan_out`.** Compares the fact with its only input on row count and gross sales, so an overlap or a gap in Type 2 dates shows up straight away.

The unique test on `int_restaurants.restaurant_name` cannot fail, because ROW_NUMBER in the same model keeps one row per name. Its annotation now says so and points to the not_null test above as the check that actually catches a duplicate restaurant.

---

## 7. The dashboard

**Tool.** Tableau, connected live to the BigQuery dataset `final_project`. The data source is `fct_order_line` related to all seven dimensions on their surrogate keys, so every view queries the star schema and none of them touches the raw export.

**Title.** Where MetroEats earns, and where it is exposed.

**Link.** TABLEAU_PUBLIC_LINK
**Screenshot.** `dashboard/metroeats_dashboard.png`

| View | Business question | What it shows | Check query |
|---|---|---|---|
| KPI band | How big is the business and how much is lost to cancellation? | delivered net sales 83,144.88, delivered orders 2,303, average order value 36.10, commission 13,764.00, cancellation rate 11.4% | D1 |
| Monthly trend | Is the August peak a trend or one good month? | net sales by full month with a three month moving average | D2 |
| Commission by city | Which partners carry the commission in each city, and which of them have left? | restaurants ranked by 2024 commission, coloured by active or inactive | D3 |
| Demand by hour | When should drivers be on the road? | delivered orders by hour, weekday against weekend | D4 |
| Loyalty tiers | Do higher tiers order more often or spend more? | orders per customer and average order value by the tier held on each order date | D5 |

**Interactive filters.** City (`dim_restaurant.city`), Cuisine (`dim_restaurant.cuisine`) and Loyalty tier (`dim_customer.loyalty_tier`) apply to every view.

**The story a manager can act on.**

1. Sales were flat through 2024 apart from August. The moving average never leaves a band between 5,956.61 and 6,755.01, so driver capacity should be planned on the steady level, not the peak.
2. Commission is concentrated. In Seattle one partner, Smoke Stack #3, earns 67.7% of the city's commission, and in San Francisco and Portland the top partner holds about 60%. Losing one restaurant there would take most of a city's revenue with it.
3. Some of that concentration has already been lost. 13.8% of 2024 commission came from partners that are inactive today, rising to 40.6% in Portland, 36.4% in Denver and 31.5% in Boston. These cities need new partners first.
4. Demand peaks at dinner, 18:00 to 20:00, on every kind of day, while weekend lunch starts an hour later than weekday lunch, so shifts should move with it.
5. Loyalty tier does not change behaviour much. Bronze customers order slightly more often than Gold, and the gap in average order value is under two dollars, so the tier programme is not driving frequency.

`sql/KwakuKyeiManu_ProjectMilestone4_DashboardChecks.sql` asks the star the same question each view asks (D1 to D5), so any number on the dashboard can be checked against SQL.

---

## 8. Assumptions and limitations

I would rather state these plainly than let a chart hide them.

- **History starts on the day of the first snapshot.** The export stores loyalty tier and commission rate as current values only, so every 2024 order joins to a first version opened on 1900-01-01. Type 2 protects every change from now on, but it cannot rebuild history nobody recorded. Tier and commission on past orders are today's values.
- **The repeated order lines are treated as real lines.** 23 (order_id, item_id) pairs appear twice. The 3 that are identical after cleaning are kept once, and the other 20 are added together as two lines of the same item. This follows my instructor's reading and adds 400.89 of delivered sales that my earlier lower quantity rule had dropped. The source owner has still not confirmed which reading is right.
- **The placeholder quantity is unknown, not zero.** 61 lines keep their row but add no units or sales.
- **A missing discount is read as no discount** in net sales, and a missing tip stays NULL. Both are stated rather than hidden.
- **Two drivers have deliveries dated before their hire date** (51 orders) and three customers ordered before they signed up. These rows are kept and flagged in the profiling, not corrected.
- **The Type 2 demonstration changed a raw table.** To show Type 2 working I ran one UPDATE on `customers` in `final_project`. In a real project the raw data would land in its own dataset and never be edited, and I would do that from the first day next time.
- **Item names are placeholders.** Every item is "Item" and an id, so the dashboard labels items by category and id.
- **February 2025 is partial** and is excluded from trends through `dim_date.month_coverage`.
- **Tableau Public stores an extract.** The published dashboard is a snapshot of the star at the time of publishing. The workbook itself connects live to BigQuery.
- **Lifetime value is a known extension, not built.** If it were added, `int_customer_value` would read `int_order_lines` and feed a Type 1 `value_tier` on `dim_customer`. It must not read `fct_order_line`, because the fact already reads `dim_customer` and the three models would form a loop that dbt refuses to build.

---

## 9. Setup instructions

You need a Google Cloud project with BigQuery, and either the dbt platform (dbt Studio) or dbt Core on your own machine.

### 9.1 Load the raw data into BigQuery

Create a dataset called `final_project`, then load each file in `data/raw/` with the header row skipped and the schema typed as below. Through the BigQuery console, use Create table, Upload, untick Auto detect, choose Edit as text and paste the schema. With the `bq` command line tool it looks like this (run from the repository folder, and replace the project id with yours).

```bash
bq mk --dataset project-89403b34-c9a3-4fc8-9d4:final_project

bq load --source_format=CSV --skip_leading_rows=1 final_project.orders data/raw/orders.csv \
order_id:INT64,order_datetime:DATETIME,customer_id:INT64,customer_name:STRING,customer_email:STRING,customer_city:STRING,customer_zip:STRING,customer_state:STRING,restaurant_id:INT64,restaurant_name:STRING,restaurant_cuisine:STRING,driver_id:INT64,item_id:INT64,item_name:STRING,item_category:STRING,unit_price:NUMERIC,quantity:INT64,line_total:NUMERIC,discount:NUMERIC,tip:NUMERIC,payment_method:STRING,order_status:STRING

bq load --source_format=CSV --skip_leading_rows=1 final_project.customers data/raw/customers.csv \
customer_id:INT64,first_name:STRING,last_name:STRING,email:STRING,phone:STRING,zip:STRING,city:STRING,state:STRING,loyalty_tier:STRING,signup_date:DATE

bq load --source_format=CSV --skip_leading_rows=1 final_project.restaurants data/raw/restaurants.csv \
restaurant_id:INT64,restaurant_name:STRING,cuisine:STRING,zip:STRING,city:STRING,state:STRING,commission_rate:NUMERIC,is_active:INT64

bq load --source_format=CSV --skip_leading_rows=1 final_project.menu_items data/raw/menu_items.csv \
item_id:INT64,restaurant_id:INT64,item_name:STRING,item_category:STRING,base_price:NUMERIC

bq load --source_format=CSV --skip_leading_rows=1 final_project.drivers data/raw/drivers.csv \
driver_id:INT64,driver_name:STRING,vehicle_type:STRING,region:STRING,hire_date:DATE,status:STRING
```

If you use a different project, change `database` in `models/staging/sources.yml` to your project id.

### 9.2 Option A, dbt Studio (dbt platform)

1. Create a project, connect it to BigQuery with a service account key, and connect this GitHub repository.
2. In your development credentials set the dataset to `final_project`, so the star is built beside the raw tables.
3. Open Studio, run the five commands in section 5, and check that `dbt test` reports 67 passes.

### 9.3 Option B, dbt Core on your own machine

```bash
git clone https://github.com/Kyei-MK/aly6600-final-project.git
cd aly6600-final-project
python -m venv .venv
source .venv/bin/activate          # Windows: .venv\Scripts\activate
pip install dbt-bigquery
```

Create `~/.dbt/profiles.yml` outside the repository. The profile name must be `default`, because that is what `dbt_project.yml` asks for.

```yaml
default:
  target: dev
  outputs:
    dev:
      type: bigquery
      method: service-account
      project: project-89403b34-c9a3-4fc8-9d4
      dataset: final_project
      keyfile: /full/path/outside/the/repo/service-account-key.json
      location: US          # use the location of your dataset
      threads: 4
```

Then run the commands in section 5. Never commit the key file. `.gitignore` already blocks every `.json` file for that reason.

### 9.4 Check the build in BigQuery

Open any file in `sql/` in the BigQuery console with Session Mode on. Each file starts with the same two lines, so every table can be called by its own name.

```sql
SET @@dataset_project_id = 'project-89403b34-c9a3-4fc8-9d4';
SET @@dataset_id = 'final_project';
```

`KwakuKyeiManu_ProjectMilestone4_DashboardChecks.sql` should return 83,144.88 delivered net sales and 2,303 delivered orders in D1.

### 9.5 Open the dashboard

Open the published link above, or open `dashboard/MetroEats_Dashboard.twbx` in Tableau Desktop. To connect it to your own copy, choose Data, Edit Data Source, sign in to Google BigQuery and select your project and the `final_project` dataset.

---

## 10. What changed after instructor feedback

| Feedback | What I changed |
|---|---|
| The lower quantity rule for repeated order lines throws away real units (Milestones 1, 2 and 3) | `int_order_lines` now removes rows that are identical after cleaning (3 pairs) and adds together the 20 pairs that differ. Delivered gross rose from 87,164.99 to 87,565.88, and the W1 and W2 results in `sql/` were refreshed |
| The unique test on `int_restaurants.restaurant_name` can never fail | Both annotations now say so and name not_null on `fct_order_line.restaurant_key` as the test that catches a restaurant entered twice |
| The `order_line_key` annotation claimed the second copies added 433.98 | Corrected. Only 3 pairs are true copies, and the 2 delivered ones are worth 33.09 |
| My DDL notes said BigQuery has no column default for 9999-12-31 and 'Y' | It does. The DDL now declares both defaults, and the note explains that dbt still sets the values itself because CREATE TABLE AS SELECT never uses defaults |
| The lifetime value extension pointed an intermediate model at a mart and formed a loop | Section 8 now builds it from `int_order_lines`, which sits upstream of both |

---

## 11. Repository map

```
aly6600-final-project/
├── README.md                 this file
├── dbt_project.yml           staging and intermediate as views, marts as tables
├── data/raw/                 the five source CSV files, unchanged
├── models/
│   ├── staging/              sources.yml, staging.yml, five stg_ models
│   ├── intermediate/         intermediate.yml, four int_ models
│   └── marts/                marts.yml, two fct_ and seven dim_ models
├── snapshots/                snap_customers.sql, snap_restaurants.sql
├── tests/                    five custom SQL tests
├── analyses/                 type2_change_demo.sql
├── sql/                      star schema DDL, window function queries,
│                             Type 2 walkthrough, dashboard check queries
├── dashboard/                Tableau workbook and dashboard screenshot
└── docs/images/              ERDs, DAG and dbt run evidence
```

---

## 12. References

dbt Labs. (n.d.-a). *Add data tests to your DAG*. dbt Developer Hub. Retrieved December 18, 2026, from https://docs.getdbt.com/docs/build/data-tests

dbt Labs. (n.d.-b). *Add snapshots to your DAG*. dbt Developer Hub. Retrieved December 18, 2026, from https://docs.getdbt.com/docs/build/snapshots

Google Cloud. (n.d.). *Specify default column values*. BigQuery documentation. Retrieved December 18, 2026, from https://cloud.google.com/bigquery/docs/default-values

Kimball, R., & Ross, M. (2013). *The data warehouse toolkit: The definitive guide to dimensional modeling* (3rd ed.). Wiley.

Tableau. (n.d.). *Google BigQuery*. Tableau Desktop and Web Authoring Help. Retrieved December 18, 2026, from https://help.tableau.com/current/pro/desktop/en-us/examples_googlebigquery.htm
