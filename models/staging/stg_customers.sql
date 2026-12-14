-- stg_customers
-- Grain: one row per customer (200).
-- Missing email and phone stay NULL here, because NULL means "not given"
-- (C7). The friendly label is added in dim_customer, where people read it.

WITH source AS (
    SELECT *
    FROM {{ source('metroeats', 'customers') }}
),

renamed AS (
    SELECT
        CAST(customer_id AS INT64)                    AS customer_id,
        TRIM(first_name)                              AS first_name,
        TRIM(last_name)                               AS last_name,
        CONCAT(TRIM(first_name), ' ', TRIM(last_name)) AS customer_name,
        LOWER(TRIM(email))                            AS email,
        TRIM(phone)                                   AS phone,
        CAST(zip AS STRING)                           AS zip,
        TRIM(city)                                    AS city,
        UPPER(TRIM(state))                            AS state,
        INITCAP(TRIM(loyalty_tier))                   AS loyalty_tier,
        CAST(signup_date AS DATE)                     AS signup_date
    FROM source
)

SELECT *
FROM renamed
