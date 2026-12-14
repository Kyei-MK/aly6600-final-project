{% snapshot snap_customers %}

{{
    config(
        target_schema=target.schema,
        unique_key='customer_id',
        strategy='check',
        check_cols=['zip', 'city', 'state', 'loyalty_tier']
    )
}}

-- Type 2 history for the customer attributes that change what a past
-- order means: where the customer lived and which tier they held.
-- Strategy is check because customers has no updated_at column, so the
-- only way to see a change is to compare values on every run.
-- Only the key and the Type 2 columns are watched. Name, email and phone
-- are Type 1 and are read from stg_customers in dim_customer, so a
-- corrected email overwrites every version instead of opening a new one.
-- The snapshot reads the staging view, not the raw table, so a change of
-- case alone (Gold against GOLD) can never open a false new version.

SELECT
    customer_id,
    zip,
    city,
    state,
    loyalty_tier
FROM {{ ref('stg_customers') }}

{% endsnapshot %}
