{{ config(materialized='table') }}

-- dim_customer   (who placed the order)
-- Grain: one row per version of a customer. 200 rows until a Type 2
-- attribute changes, then one more row for every change.
--
-- Type 2 attributes (zip, city, state, loyalty_tier) come from the
-- snapshot version. Type 1 attributes (name, email, phone) come from the
-- current staging row, so a correction overwrites every version.
-- signup_date is Type 0.
--
-- Surrogate key: FARM_FINGERPRINT of customer_id and the version number.
-- It is an INT64, the same on every rebuild, and different for every
-- version, which the natural key alone cannot be (Module 12).
--
-- Effective dating. dbt_valid_from is the moment the snapshot first saw a
-- version. The first snapshot ran long after the 2024 orders, so the first
-- version is opened from 1900-01-01, otherwise no historical order would
-- find a customer row. Later versions start on the day they were seen,
-- and the row before ends the day before, so two versions never overlap.
-- 9999-12-31 marks the open row instead of NULL, because a BETWEEN
-- against NULL is never true and would drop every current customer.

WITH customer_version AS (
    SELECT
        snap.customer_id,
        snap.zip,
        snap.city,
        snap.state,
        snap.loyalty_tier,
        snap.dbt_valid_from,
        snap.dbt_valid_to,
        ROW_NUMBER() OVER (
            PARTITION BY snap.customer_id
            ORDER BY snap.dbt_valid_from
        ) AS version_number
    FROM {{ ref('snap_customers') }} AS snap
),

current_customer AS (
    SELECT *
    FROM {{ ref('stg_customers') }}
)

SELECT
    FARM_FINGERPRINT(
        CONCAT(CAST(version.customer_id AS STRING), '|', CAST(version.version_number AS STRING))
    )                                                   AS customer_key,
    version.customer_id,
    current_customer.customer_name,
    COALESCE(current_customer.email, 'Not provided')    AS email_address,
    COALESCE(current_customer.phone, 'Not provided')    AS phone_number,
    version.zip,
    version.city,
    version.state,
    version.loyalty_tier,
    current_customer.signup_date,
    version.version_number,
    CASE
        WHEN version.version_number = 1 THEN DATE '1900-01-01'
        ELSE DATE(version.dbt_valid_from)
    END                                                 AS effective_date,
    COALESCE(
        DATE_SUB(DATE(version.dbt_valid_to), INTERVAL 1 DAY),
        DATE '9999-12-31'
    )                                                   AS expiration_date,
    CASE
        WHEN version.dbt_valid_to IS NULL THEN 'Y'
        ELSE 'N'
    END                                                 AS is_current
FROM customer_version AS version
INNER JOIN current_customer
        ON version.customer_id = current_customer.customer_id
