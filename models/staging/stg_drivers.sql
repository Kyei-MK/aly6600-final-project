-- stg_drivers
-- Grain: one row per driver (30). The cleanest table in the export (D1),
-- so staging only casts and renames. status is renamed employment_status
-- so it cannot be confused with order_status in a joined query.

WITH source AS (
    SELECT *
    FROM {{ source('metroeats', 'drivers') }}
),

renamed AS (
    SELECT
        CAST(driver_id AS INT64)    AS driver_id,
        TRIM(driver_name)           AS driver_name,
        INITCAP(TRIM(vehicle_type)) AS vehicle_type,
        INITCAP(TRIM(region))       AS region,
        CAST(hire_date AS DATE)     AS hire_date,
        INITCAP(TRIM(status))       AS employment_status
    FROM source
)

SELECT *
FROM renamed
