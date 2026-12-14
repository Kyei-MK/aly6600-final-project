{{ config(materialized='table') }}

-- dim_time_of_day   (what part of the day)
-- Grain: one row per hour of the day (24).
-- order_datetime is local time with minute precision (O23), so hour of
-- day means the same thing in every city. The day parts are the ones I
-- used in Milestone 1 (O23), which showed lunch and dinner peaks in both
-- Massachusetts and Washington. Kept apart from dim_date so the date
-- table stays at 731 rows instead of 731 x 24.

WITH hour_of_day AS (
    SELECT hour_24
    FROM UNNEST(GENERATE_ARRAY(0, 23)) AS hour_24
)

SELECT
    hour_24                                         AS time_of_day_key,
    hour_24,
    FORMAT('%02d:00 to %02d:59', hour_24, hour_24)  AS hour_label,
    CASE
        WHEN hour_24 BETWEEN 0 AND 5   THEN 'Night'
        WHEN hour_24 BETWEEN 6 AND 10  THEN 'Morning'
        WHEN hour_24 BETWEEN 11 AND 13 THEN 'Lunch'
        WHEN hour_24 BETWEEN 14 AND 16 THEN 'Afternoon'
        WHEN hour_24 BETWEEN 17 AND 20 THEN 'Dinner'
        ELSE 'Late evening'
    END                                             AS day_part,
    CASE
        WHEN hour_24 BETWEEN 11 AND 13 THEN 'Meal peak'
        WHEN hour_24 BETWEEN 17 AND 20 THEN 'Meal peak'
        ELSE 'Off peak'
    END                                             AS demand_period
FROM hour_of_day
