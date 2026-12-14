{{ config(materialized='table') }}

-- dim_driver   (who delivered the order)
-- Grain: one row per driver (30). All attributes Type 1, hire_date Type 0.
-- employment_status is Type 1 on purpose: a delivery already proves the
-- driver was working that day, so the history of the flag would answer
-- no order question that the current value does not.
-- operating_city is derived in int_driver_city because the source has no
-- city for a driver and region cannot stand in for one (D4).

WITH driver AS (
    SELECT *
    FROM {{ ref('stg_drivers') }}
),

driver_city AS (
    SELECT *
    FROM {{ ref('int_driver_city') }}
)

SELECT
    FARM_FINGERPRINT(CAST(driver.driver_id AS STRING))  AS driver_key,
    driver.driver_id,
    driver.driver_name,
    driver.vehicle_type,
    driver.region,
    COALESCE(driver_city.operating_city, 'No deliveries yet') AS operating_city,
    driver.hire_date,
    driver.employment_status
FROM driver
LEFT JOIN driver_city
       ON driver.driver_id = driver_city.driver_id
