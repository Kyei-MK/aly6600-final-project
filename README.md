# MetroEats Star Schema and Analytics Pipeline

**ALY 6600 Data Warehousing & Querying, Final Project (Milestone 4 capstone)**
Kwaku Kyei Manu, Northeastern University, Fall 2026

This repository turns a messy food delivery export into a tested star schema in BigQuery and a Tableau dashboard that reads it. Everything a new team member needs is here: the raw data, the dbt project that builds the warehouse, the SQL I used to check it, and the steps to run it from nothing.

**Dashboard:** Tableau workbook `dashboard/MetroEats_Dashboard.twbx`, with a screenshot in `dashboard/metroeats_tableau_dashboard.png`.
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
| 4 | Fixed the issues my instructor raised, built a dashboard on the star and documented the whole pipeline | The cleaning rule I trusted for three milestones was throwing real sales away |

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

**Tool.** Tableau Desktop. The packaged workbook is `dashboard/MetroEats_Dashboard.twbx`, which carries its own extract, so it opens without any connection. It reads `data/dashboard/metroeats_star.csv`, the result of `sql/KwakuKyeiManu_ProjectMilestone4_DashboardExtract.sql`, which joins `fct_order_line` to `dim_date`, `dim_time_of_day`, `dim_restaurant` and `dim_order_profile` on their surrogate keys. With no filters the KPIs match the D1 check to the cent (83,144.88, 2,303, 13,764.00, 12.5%).

**Why an extract and not a live connection.** Tableau's Google sign in on my Mac could list my projects but never showed the `final_project` dataset, and the JDBC connector needed a driver that was not installed. The extract is one query over the star, so the dashboard still reads only the dimensional model.

**Screenshot.** `dashboard/metroeats_tableau_dashboard.png`.

![MetroEats Tableau dashboard](dashboard/metroeats_tableau_dashboard.png)

### The question it answers

**Where should MetroEats act first to protect its revenue?** The KPI band and three views answer it in order, each one ruling something in or out, and a text panel on the dashboard states the action they lead to. All three filters apply to every sheet.

| Step | View | Business question | What it shows | Check |
|---|---|---|---|---|
| 0 | KPI band | How big is the business, and how much of MetroEats' own revenue is already at risk? | delivered net sales 83,144.88, delivered orders 2,303, commission earned 13,764.00, **12.5% of commission from partners who have left**. The cancellation rate (11.4%) is in the D1 check | D1 |
| 1 | Monthly trend | Is demand growing on its own? | delivered net sales by full month, January 2024 to January 2025 (the four days of February 2025 are filtered out). The three month moving average in D2 stays between 5,956.61 and 6,755.01, so demand is flat and growth will not rescue a lost partner | D2 |
| 2 | Commission by city | Which partners carry each city, and who has already left? | every restaurant's commission grouped by city and sorted, orange for partners now inactive, with the date of their last delivered order in the tooltip. Shares of city commission come from D3 | D3 |
| 3 | Demand by hour | When does a replacement partner, and the drivers serving it, need to be open? | delivered orders by hour, weekday against weekend. Dinner, 18:00 to 20:00, is the peak every day, and weekend lunch starts an hour later | D4 |
| supporting check | Loyalty tiers | Would loyalty spending be a better lever? | kept in SQL rather than on the dashboard: average order value and orders per customer by tier. The spread is 1.68 an order and under half an order per customer, so it would not | D5 |

### The insight

The source keeps only a current active flag, with no end date, so in Milestone 2 I could not say when partners left. The star can, because each partner's last delivered order is a date on the fact. **All 11 inactive partners stopped trading during 2024, between 10 May and 21 November.** Together they earned 1,726.77, one dollar in every eight of MetroEats' commission, and they carried 38.6% of Portland's commission (Green Fork, last order 19 October), 31.7% of Denver's and 29.6% of Boston's (El Toro #4, the city's top earner, last order 14 August). The partners who remain are just as concentrated: Smoke Stack #3 earns 67.0% of Seattle's commission, Bangkok Bites #4 59.3% of San Francisco's, and Sakura House #4 is now Portland's only partner.

**Recommended action (shown on the dashboard).** Put partner retention ahead of customer marketing. Protect the single partners that carry Seattle, San Francisco and Portland, and recruit replacements in Portland, Denver and Boston that are open for the dinner peak.

### Why these filters and KPIs

- **City** (`dim_restaurant.city`), because the action is decided city by city.
- **Cuisine** (`dim_restaurant.cuisine`), because a replacement partner is recruited for a cuisine the city has lost.
- **Activity Status** (`dim_restaurant.activity_status`), because it isolates the partners who left. Set to Inactive, the trend line stops after November 2024, which shows the exits in one click.
- **Commission** rather than sales is the headline money KPI, because commission is the part of each order MetroEats keeps. The share from partners who left turns the risk into one number.

### How it queries the star

- One data source, built by one query over the star: `fct_order_line` joined to four dimensions on their surrogate keys. No raw table, staging view or snapshot is used.
- The joins are inner joins, which is safe because the dbt tests (not_null and relationships on every foreign key) prove every fact row finds its dimension row. The extract keeps all 4,988 lines, so nothing is lost.
- Selecting only the columns the views need keeps the extract small (26 columns). Each measure is defined once, as a Tableau calculated field: delivered net sales, distinct delivered orders, delivered commission and the share from partners who left. Every view and KPI reuses them, so the numbers cannot drift apart, and orders are counted with COUNTD so an order with several lines counts once.
- The marts are tables, not views, and `fct_order_line` is clustered on `date_key` and `restaurant_key`, the columns the views filter by, so BigQuery scans less for each query.
- Measures are calculated fields over the fact (for example `COUNTD` of order_id for orders), so no view ever sums an order value at the line grain.

`sql/KwakuKyeiManu_ProjectMilestone4_DashboardChecks.sql` asks the star the same question each view asks (D1 to D5), so any number on the dashboard can be checked against SQL.

---

## 8. Assumptions and limitations

Each limit below comes with what it does to the numbers, because a limitation without a consequence tells a reader nothing.

| Limitation | Consequence |
|---|---|
| **History starts on the day of the first snapshot.** The export stores loyalty tier and commission rate as current values only, so every past order joins to a first version opened on 1900-01-01. | Tier and commission on 2024 orders are today's values. If a restaurant's rate changed during 2024, its 2024 commission is wrong by that difference and nothing in the data shows it. Type 2 protects only changes from December 2026 onward. |
| **The 20 repeated items that differ are treated as two real lines.** This follows my instructor's reading, and the source owner has not confirmed it. | It adds 400.89 to delivered gross. If the second rows were really corrections, sales are overstated by that much. |
| **Partner exit dates are inferred.** The last delivered order is used as the date a partner left. | A partner who stopped getting orders but stayed on contract would look like an exit, and the true end date could be later. The dates show when revenue stopped, not when a contract ended. |
| **The placeholder quantity is unknown, not zero.** 61 lines keep their row but add no units or sales. | Sales and units are understated by whatever those 61 lines really held. In the raw export the 99 rows carried 47.1% of line_total, so treating them as real would have been far worse. |
| **A missing discount is read as no discount** in net sales, and a missing tip stays NULL. | Net sales are slightly overstated if any of the 15.6% of lines without a recorded discount had one. Average tip uses only orders where a tip was recorded. |
| **Two drivers have 51 deliveries dated before their hire date**, and three customers ordered before they signed up. The rows are kept. | Any tenure measure, such as orders in a driver's first month, would be wrong for those people until the source owner fixes the dates. |
| **The Type 2 demonstration changed a raw table.** One UPDATE on `customers` moved customer 12 from Bronze to Silver. | `final_project.customers` no longer matches `data/raw/customers.csv`. A fresh load gives 200 rows in `dim_customer`, my build gives 201. |
| **Item names are placeholders** ("Item" and an id). | The dashboard cannot name best sellers, only categories. |
| **February 2025 holds four days.** | It is excluded from every trend through `dim_date.month_coverage`, and the KPIs include it, so they cover January 2024 to 4 February 2025. |
| **The dashboard reads an extract, not a live connection.** | It is a copy of the star at the time of the extract. After a dbt rebuild, rerun the extract query and refresh the data source, or the dashboard will show old numbers. |
| **Lifetime value is designed, not built.** If added, `int_customer_value` must read `int_order_lines` and feed a Type 1 `value_tier` on `dim_customer`. | Reading `fct_order_line` instead would create a loop (the fact already reads `dim_customer`) and dbt would refuse to build. |

---

## 9. Setup instructions

### 9.0 What you need

| Need | Detail |
|---|---|
| Google Cloud project with BigQuery | billing enabled, because the Type 2 demonstration runs an UPDATE, which the free sandbox blocks |
| A service account and JSON key | roles **BigQuery Data Editor** and **BigQuery Job User**, created under IAM & Admin, Service Accounts, then Keys, Add key, JSON. Keep the key outside the repository |
| dbt | either the dbt platform (dbt Studio) or dbt Core **1.10 or later** with `dbt-bigquery`. The YAML uses the `arguments:` form for generic tests, which older versions reject |
| Tableau Desktop or the free Tableau Reader | to open `MetroEats_Dashboard.twbx` |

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
pip install "dbt-bigquery>=1.10"
dbt --version                      # should show 1.10 or later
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

Open `dashboard/MetroEats_Dashboard.twbx` in Tableau Desktop or Tableau Reader. To show your own build, run `sql/KwakuKyeiManu_ProjectMilestone4_DashboardExtract.sql` in BigQuery, choose Save Results, CSV (local file), save it over `data/dashboard/metroeats_star.csv`, then in Tableau choose Data, metroeats_star, Edit Data Source and point it at the new file.

With no filters the KPIs should match D1 in the check file: 83,144.88, 2,303, 13,764.00 and 12.5%.

---

## 10. What changed after instructor feedback

| Feedback | What I changed |
|---|---|
| The lower quantity rule for repeated order lines throws away real units (Milestones 1, 2 and 3) | `int_order_lines` now removes rows that are identical after cleaning (3 pairs) and adds together the 20 pairs that differ. Delivered gross rose from 87,164.99 to 87,565.88, and the W1 and W2 results in `sql/` were refreshed |
| The unique test on `int_restaurants.restaurant_name` can never fail | Both annotations now say so and name not_null on `fct_order_line.restaurant_key` as the test that catches a restaurant entered twice |
| The `order_line_key` annotation claimed the second copies added 433.98 | Corrected. Only 3 pairs are true copies, and the 2 delivered ones are worth 33.09 |
| My DDL notes said BigQuery has no column default for 9999-12-31 and 'Y' | It does. The DDL now declares both defaults, and the note explains that dbt still sets the values itself because CREATE TABLE AS SELECT never uses defaults |
| The lifetime value extension pointed an intermediate model at a mart and formed a loop | Section 8 now builds it from `int_order_lines`, which sits upstream of both |
| (my own addition) The DDL clustered both facts but the dbt models did not | `fct_order_line` and `fct_order` now set `cluster_by` to match the DDL, which the dashboard benefits from |

---

## 11. Repository map

```
aly6600-final-project/
├── README.md                 this file
├── dbt_project.yml           staging and intermediate as views, marts as tables
├── data/raw/                 the five source CSV files, unchanged
├── data/dashboard/           metroeats_star.csv, the extract the dashboard reads
├── models/
│   ├── staging/              sources.yml, staging.yml, five stg_ models
│   ├── intermediate/         intermediate.yml, four int_ models
│   └── marts/                marts.yml, two fct_ and seven dim_ models
├── snapshots/                snap_customers.sql, snap_restaurants.sql
├── tests/                    five custom SQL tests
├── analyses/                 type2_change_demo.sql
├── sql/                      star schema DDL, window function queries,
│                             Type 2 walkthrough, dashboard checks and extract,
│                             queries run in the recorded presentation
├── dashboard/                MetroEats_Dashboard.twbx and its screenshot
└── docs/images/              ERDs, DAG and dbt run evidence
```

---

## 12. References

dbt Labs. (n.d.-a). *Add data tests to your DAG*. dbt Developer Hub. Retrieved December 18, 2026, from https://docs.getdbt.com/docs/build/data-tests

dbt Labs. (n.d.-b). *Add snapshots to your DAG*. dbt Developer Hub. Retrieved December 18, 2026, from https://docs.getdbt.com/docs/build/snapshots

Google Cloud. (n.d.). *Specify default column values*. BigQuery documentation. Retrieved December 18, 2026, from https://cloud.google.com/bigquery/docs/default-values

Kimball, R., & Ross, M. (2013). *The data warehouse toolkit: The definitive guide to dimensional modeling* (3rd ed.). Wiley.

Tableau. (n.d.). *Text file*. Tableau Desktop and Web Authoring Help. Retrieved December 18, 2026, from https://help.tableau.com/current/pro/desktop/en-us/examples_text.htm
