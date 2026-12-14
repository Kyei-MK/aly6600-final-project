# aly6600-final-project

MetroEats star schema built with dbt on BigQuery.
ALY6600 Data Warehousing & Querying, Final Project Milestone 3.
Kwaku Kyei Manu.

## What the pipeline builds

| Layer | Models | Built as |
|---|---|---|
| Source | `metroeats.orders`, `customers`, `restaurants`, `menu_items`, `drivers` in `final_project` | loaded tables |
| Staging | `stg_orders`, `stg_customers`, `stg_restaurants`, `stg_menu_items`, `stg_drivers` | views |
| Intermediate | `int_order_lines`, `int_orders`, `int_restaurants`, `int_driver_city` | views |
| Snapshots | `snap_customers` (Type 2 on zip, city, state, loyalty_tier), `snap_restaurants` (Type 2 on commission_rate) | snapshot tables |
| Marts | `fct_order_line`, `fct_order`, `dim_customer`, `dim_restaurant`, `dim_menu_item`, `dim_driver`, `dim_date`, `dim_time_of_day`, `dim_order_profile` | tables |

Grain of the central fact: one row per menu item on a customer's order (4,988 rows).
`fct_order` holds the order-grain facts (tip) at one row per order (2,600 rows).

## Setup

1. In dbt Studio, set the development dataset to `final_project`
   (Account settings, Credentials, Dataset), so the star is built next to the
   raw tables and can be queried with the session defaults used in the course.
2. The source is declared in `models/staging/sources.yml`
   (database `project-89403b34-c9a3-4fc8-9d4`, schema `final_project`).

## Run order

```
dbt debug
dbt run --select staging intermediate
dbt snapshot
dbt run
dbt test
```

The snapshots read `stg_customers` and `int_restaurants`, so those views must
exist before the first `dbt snapshot`. `dim_customer` and `dim_restaurant` read
the snapshots, so the snapshot runs before the full `dbt run`. `dbt build` also
works and orders everything itself.

## Showing Type 2 working

`analyses/type2_change_demo.sql` holds the before and after queries and the one
UPDATE (customer 12, Bronze to Silver). Run the queries, run the UPDATE in the
BigQuery console, then `dbt snapshot` and `dbt run` again, and run the queries
once more.

## Tests

67 data tests: generic tests in `staging.yml`, `intermediate.yml` and
`marts.yml`, each annotated with why it matters for this data, and five custom
SQL tests in `tests/`.
