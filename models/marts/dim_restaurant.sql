{{ config(materialized='table') }}

-- dim_restaurant   (where the food came from, and on what terms)
-- Grain: one row per version of a restaurant. 40 rows until a
-- commission_rate changes.
--
-- commission_rate is Type 2 and comes from the snapshot version. Every
-- other attribute is Type 1 and comes from int_restaurants, which has
-- already removed the duplicate ids and split the chain from the name.
-- The chain hierarchy (location -> chain -> cuisine) is flattened into
-- this one table rather than snowflaked into a chain table.
-- Effective dating follows the same rule as dim_customer.

WITH restaurant_version AS (
    SELECT
        snap.restaurant_id,
        snap.commission_rate,
        snap.dbt_valid_from,
        snap.dbt_valid_to,
        ROW_NUMBER() OVER (
            PARTITION BY snap.restaurant_id
            ORDER BY snap.dbt_valid_from
        ) AS version_number
    FROM {{ ref('snap_restaurants') }} AS snap
),

current_restaurant AS (
    SELECT *
    FROM {{ ref('int_restaurants') }}
)

SELECT
    FARM_FINGERPRINT(
        CONCAT(CAST(version.restaurant_id AS STRING), '|', CAST(version.version_number AS STRING))
    )                                            AS restaurant_key,
    version.restaurant_id,
    current_restaurant.restaurant_name,
    current_restaurant.chain_name,
    current_restaurant.location_label,
    current_restaurant.cuisine,
    current_restaurant.city,
    current_restaurant.state,
    version.commission_rate,
    CASE
        WHEN current_restaurant.is_active THEN 'Active'
        ELSE 'Inactive'
    END                                          AS activity_status,
    version.version_number,
    CASE
        WHEN version.version_number = 1 THEN DATE '1900-01-01'
        ELSE DATE(version.dbt_valid_from)
    END                                          AS effective_date,
    COALESCE(
        DATE_SUB(DATE(version.dbt_valid_to), INTERVAL 1 DAY),
        DATE '9999-12-31'
    )                                            AS expiration_date,
    CASE
        WHEN version.dbt_valid_to IS NULL THEN 'Y'
        ELSE 'N'
    END                                          AS is_current
FROM restaurant_version AS version
INNER JOIN current_restaurant
        ON version.restaurant_id = current_restaurant.restaurant_id
