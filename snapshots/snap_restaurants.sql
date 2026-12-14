{% snapshot snap_restaurants %}

{{
    config(
        target_schema=target.schema,
        unique_key='restaurant_id',
        strategy='check',
        check_cols=['commission_rate']
    )
}}

-- Type 2 history for commission_rate. Commission is money MetroEats earns,
-- and in Milestone 2 (A2) I could only price 2024 orders at today's rate.
-- From the first snapshot onward, each order line is matched to the rate
-- in force on its order date. is_active is deliberately not watched: an
-- order already proves the restaurant was open that day, so its history
-- adds nothing to order analysis and it stays Type 1.

SELECT
    restaurant_id,
    commission_rate
FROM {{ ref('int_restaurants') }}

{% endsnapshot %}
