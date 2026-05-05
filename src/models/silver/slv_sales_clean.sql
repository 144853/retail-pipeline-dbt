{#
    Model: slv_sales_clean
    Layer: Silver
    Purpose:
        Cleans and enriches bronze sales data. Deduplicates on transaction_id
        (keeping the latest ingestion), casts types explicitly, and normalizes
        all monetary amounts to USD using the currency_to_usd macro.
    Inputs:
        - ref('br_sales')
        - ref('fx_rates') — seed with exchange rates
    Outputs:
        - silver.slv_sales_clean — deduplicated, type-safe, USD-normalized sales
    Idempotency:
        Incremental MERGE on transaction_id. The dedup CTE uses row_number()
        so reprocessing the same data yields identical results.
    Partition / Cluster Strategy:
        Clustered by [customer_id, product_id] to accelerate joins in
        the gold layer aggregations.
#}

{{
    config(
        materialized = 'incremental',
        unique_key   = 'transaction_id',
        incremental_strategy = 'merge',
        cluster_by   = ['customer_id', 'product_id']
    )
}}

with source as (

    select * from {{ ref('br_sales') }}
    {% if is_incremental() %}
        -- Only reprocess rows that arrived since the last run
        where ingestion_ts > (select max(ingestion_ts) from {{ this }})
    {% endif %}

),

deduplicated as (

    -- Keep only the most recently ingested version of each transaction.
    -- Duplicates can arrive when Snowpipe retries or source replays occur.
    select
        *,
        row_number() over (
            partition by transaction_id
            order by ingestion_ts desc
        ) as _rn
    from source

),

cleaned as (

    select
        -- Explicit casts to enforce types at the silver boundary
        transaction_id::varchar                     as transaction_id,
        customer_id::varchar                        as customer_id,
        product_id::varchar                         as product_id,
        store_id::varchar                           as store_id,
        quantity::integer                            as quantity,
        unit_price::decimal(18,2)                   as unit_price,
        currency::varchar(3)                        as currency,
        transaction_date::date                      as transaction_date,

        -- Normalize to USD so downstream gold models never deal with FX
        {{ currency_to_usd('unit_price', 'currency') }} as unit_price_usd,

        -- Derived measure in USD
        (quantity * {{ currency_to_usd('unit_price', 'currency') }})::decimal(18,2)
            as total_amount_usd,

        -- Carry audit columns forward for lineage
        ingestion_ts,
        source_file,

        -- Silver-layer processing timestamp
        current_timestamp()                         as cleaned_at

    from deduplicated
    -- Discard duplicates — only keep the latest version
    where _rn = 1

)

select * from cleaned
