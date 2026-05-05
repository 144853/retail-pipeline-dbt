{#
    Model: gld_daily_sales_by_region
    Layer: Gold
    Purpose:
        Aggregates cleaned sales by date and region for executive dashboards.
        Joins to the region_mapping seed to translate store_id into a
        human-readable region.
    Inputs:
        - ref('slv_sales_clean')
        - ref('region_mapping') — seed mapping store_id to region
    Outputs:
        - gold.gld_daily_sales_by_region — one row per (report_date, region)
    Idempotency:
        Materialized as table (full rebuild). Deterministic aggregation
        ensures identical results on every run.
    Partition / Cluster Strategy:
        Partition by report_date for time-range pruning.
        Clustered by region for dashboard filter performance.
#}

{{
    config(
        materialized = 'table',
        partition_by = {'field': 'report_date', 'data_type': 'date'},
        cluster_by   = ['region']
    )
}}

with sales as (

    select
        transaction_date    as report_date,
        store_id,
        total_amount_usd,
        quantity
    from {{ ref('slv_sales_clean') }}

),

region_map as (

    select
        store_id,
        region
    from {{ ref('region_mapping') }}

),

joined as (

    select
        s.report_date,
        -- Default to 'Unknown' when a store has no mapping yet
        coalesce(r.region, 'Unknown')               as region,
        s.total_amount_usd,
        s.quantity
    from sales s
    left join region_map r
        on s.store_id = r.store_id

)

select
    report_date,
    region,
    sum(total_amount_usd)::decimal(18,2)            as total_revenue_usd,
    sum(quantity)                                    as total_units_sold,
    count(*)                                        as transaction_count,
    -- Average order value helps spot pricing anomalies
    (sum(total_amount_usd) / nullif(count(*), 0))::decimal(18,2)
                                                    as avg_order_value_usd
from joined
group by report_date, region
