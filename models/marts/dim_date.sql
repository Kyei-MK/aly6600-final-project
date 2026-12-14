{{ config(materialized='table') }}

-- dim_date   (when the order was placed)
-- Grain: one row per calendar day, whole years around the order data
-- (2024-01-01 to 2025-12-31, 731 rows).
-- date_key is the date written as YYYYMMDD, the one place a readable
-- key is normal, because a day never changes meaning.
-- month_coverage exists because February 2025 holds only four days of
-- orders (O22). A trend chart that filters on 'Full month' cannot show a
-- collapse that never happened.

WITH date_range AS (
    SELECT
        DATE_TRUNC(MIN(order_date), YEAR)  AS first_date,
        LAST_DAY(MAX(order_date), YEAR)    AS last_date,
        MAX(order_date)                    AS last_order_date
    FROM {{ ref('int_orders') }}
),

calendar AS (
    SELECT
        calendar_date,
        date_range.last_order_date
    FROM date_range
    CROSS JOIN UNNEST(
        GENERATE_DATE_ARRAY(date_range.first_date, date_range.last_date)
    ) AS calendar_date
)

SELECT
    CAST(FORMAT_DATE('%Y%m%d', calendar_date) AS INT64)  AS date_key,
    calendar_date                                        AS full_date,
    FORMAT_DATE('%A', calendar_date)                     AS day_name,
    EXTRACT(DAYOFWEEK FROM calendar_date)                AS day_of_week_number,
    CASE
        WHEN EXTRACT(DAYOFWEEK FROM calendar_date) IN (1, 7) THEN 'Weekend'
        ELSE 'Weekday'
    END                                                  AS day_type,
    EXTRACT(MONTH FROM calendar_date)                    AS month_number,
    FORMAT_DATE('%B', calendar_date)                     AS month_name,
    DATE_TRUNC(calendar_date, MONTH)                     AS month_start_date,
    EXTRACT(QUARTER FROM calendar_date)                  AS quarter_number,
    EXTRACT(YEAR FROM calendar_date)                     AS year_number,
    CASE
        WHEN LAST_DAY(calendar_date, MONTH) <= last_order_date THEN 'Full month'
        WHEN DATE_TRUNC(calendar_date, MONTH) <= last_order_date THEN 'Partial month'
        ELSE 'No data yet'
    END                                                  AS month_coverage
FROM calendar
