{#
    Model: gld_top_products_30d
    Layer: Gold
    Purpose:
        Ranks products by total revenue over a rolling 30-day window
        (last 30 days from the current date). Used by merchandising
        dashboards to identify trending products.
    Inputs:
        - ref('slv_sales_clean')
        - ref('slv_products_usd')
    Outputs:
        - gold.gld_top_products_30d — one row per product, ranked by revenue
    Idempotency:
        Materialized as table (full rebuild). The 30-day window is
        anchored to current_date() so results change daily but are
        deterministic for a given run date.
    Partition / Cluster Strategy:
        No partitioning — small result set (one row per product).
        Ordered by revenue_rank for top-N queries.
#}

{{
    config(
        materialized = 'table'
    )
}}

with recent_sales as (

    -- Filter to the rolling 30-day window using a simple date range.
    -- No self-join needed — the window is relative to current_date().
    select
        product_id,
        total_amount_usd,
        quantity
    from {{ ref('slv_sales_clean') }}
    where transaction_date >= dateadd(day, -30, current_date())

),

product_totals as (

    select
        rs.product_id,
        p.product_name,
        p.category,
        sum(rs.total_amount_usd)::decimal(18,2)    as total_revenue_usd,
        sum(rs.quantity)                            as total_units_sold,
        count(*)                                   as transaction_count
    from recent_sales rs
    inner join {{ ref('slv_products_usd') }} p
        on rs.product_id = p.product_id
    group by rs.product_id, p.product_name, p.category

),

ranked as (

    select
        *,
        -- Dense rank so tied products share the same rank position
        dense_rank() over (
            order by total_revenue_usd desc
        )                                           as revenue_rank,

        -- Percent of total revenue for context
        (total_revenue_usd / nullif(sum(total_revenue_usd) over (), 0) * 100
        )::decimal(5,2)                             as pct_of_total_revenue,

        -- Window boundaries for documentation / debugging
        dateadd(day, -30, current_date())           as window_start,
        current_date()                              as window_end

    from product_totals

)

select * from ranked
-- Order by rank so SELECT * LIMIT N gives top-N products
order by revenue_rank
