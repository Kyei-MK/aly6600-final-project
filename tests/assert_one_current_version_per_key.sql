-- Custom test: every customer and every restaurant has exactly one open
-- Type 2 version, and versions of the same key never overlap in time.
-- Two open versions would put a customer in two cities "today", and an
-- overlap would let one order match two versions in the fact join.
-- Returns the natural keys that break either rule.

WITH customer_version AS (
    SELECT
        'dim_customer'  AS dimension_name,
        customer_id     AS natural_key,
        effective_date,
        expiration_date,
        is_current
    FROM {{ ref('dim_customer') }}
),

restaurant_version AS (
    SELECT
        'dim_restaurant' AS dimension_name,
        restaurant_id    AS natural_key,
        effective_date,
        expiration_date,
        is_current
    FROM {{ ref('dim_restaurant') }}
),

all_version AS (
    SELECT * FROM customer_version
    UNION ALL
    SELECT * FROM restaurant_version
),

open_version_count AS (
    SELECT
        dimension_name,
        natural_key,
        COUNTIF(is_current = 'Y') AS open_versions
    FROM all_version
    GROUP BY
        dimension_name,
        natural_key
),

next_version AS (
    SELECT
        dimension_name,
        natural_key,
        expiration_date,
        LEAD(effective_date) OVER (
            PARTITION BY dimension_name, natural_key
            ORDER BY effective_date
        ) AS next_effective_date
    FROM all_version
)

SELECT
    dimension_name,
    natural_key,
    'open versions not equal to 1' AS problem
FROM open_version_count
WHERE open_versions <> 1

UNION ALL

SELECT
    dimension_name,
    natural_key,
    'versions overlap' AS problem
FROM next_version
WHERE next_effective_date IS NOT NULL
  AND next_effective_date <= expiration_date
