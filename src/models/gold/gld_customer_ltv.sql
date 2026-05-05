{#
    Model: gld_customer_ltv
    Layer: Gold
    Purpose:
        Calculates lifetime value (LTV) per customer by summing all
        historical sales. Joins to the current SCD2 record only so
        each customer appears once with their latest address.
    Inputs:
        - ref('slv_sales_clean')
        - ref('slv_customers_scd2') — filtered to is_current = true
    Outputs:
        - gold.gld_customer_ltv — one row per customer with LTV metrics
    Idempotency:
        Materialized as table (full rebuild). Deterministic aggregation
        over the full sales history.
    Partition / Cluster Strategy:
        No partitioning — one row per customer.
        Could cluster by state for regional analytics if needed.
#}

{{
    config(
        materialized = 'table'
    )
}}

with customer_current as (

    -- Only the active SCD2 record — avoids double-counting customers
    -- who have multiple historical versions
    select
        customer_id,
        first_name,
        last_name,
        email,
        city,
        state,
        signup_date
    from {{ ref('slv_customers_scd2') }}
    where is_current = true

),

sales_agg as (

    select
        customer_id,
        sum(total_amount_usd)::decimal(18,2)        as lifetime_revenue_usd,
        count(*)                                    as lifetime_order_count,
        sum(quantity)                               as lifetime_units_purchased,
        min(transaction_date)                       as first_purchase_date,
        max(transaction_date)                       as last_purchase_date,
        -- Average order value across entire history
        (sum(total_amount_usd) / nullif(count(*), 0))::decimal(18,2)
                                                    as avg_order_value_usd
    from {{ ref('slv_sales_clean') }}
    -- Exclude anonymous sales that have no customer linkage
    where customer_id is not null
    group by customer_id

),

final as (

    select
        c.customer_id,
        c.first_name,
        c.last_name,
        c.email,
        c.city,
        c.state,
        c.signup_date,

        -- LTV metrics
        coalesce(s.lifetime_revenue_usd, 0)         as lifetime_revenue_usd,
        coalesce(s.lifetime_order_count, 0)          as lifetime_order_count,
        coalesce(s.lifetime_units_purchased, 0)      as lifetime_units_purchased,
        s.first_purchase_date,
        s.last_purchase_date,
        coalesce(s.avg_order_value_usd, 0)           as avg_order_value_usd,

        -- Days since last purchase — useful for churn detection
        datediff(day, s.last_purchase_date, current_date())
                                                    as days_since_last_purchase,

        -- Customer tenure in days from signup
        datediff(day, c.signup_date, current_date())
                                                    as tenure_days

    from customer_current c
    left join sales_agg s
        on c.customer_id = s.customer_id

)

select * from final
