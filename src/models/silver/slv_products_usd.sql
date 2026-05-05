{#
    Model: slv_products_usd
    Layer: Silver
    Purpose:
        Normalizes product catalog prices to USD and standardizes category
        values (title-case, trimmed). Ensures consistent product dimension
        for gold-layer joins.
    Inputs:
        - ref('br_products')
        - ref('fx_rates') — seed with exchange rates
    Outputs:
        - silver.slv_products_usd — one row per product, price in USD,
          category standardized
    Idempotency:
        Incremental MERGE on product_id. Deterministic transformations
        make reruns safe.
    Partition / Cluster Strategy:
        Clustered by [product_id] for fast lookups from gold-layer joins.
#}

{{
    config(
        materialized = 'incremental',
        unique_key   = 'product_id',
        incremental_strategy = 'merge',
        cluster_by   = ['product_id']
    )
}}

with source as (

    select * from {{ ref('br_products') }}
    {% if is_incremental() %}
        -- Only pick up products whose bronze row changed since last run
        where ingestion_ts > (select max(ingestion_ts) from {{ this }})
    {% endif %}

),

standardized as (

    select
        product_id::varchar                         as product_id,
        trim(product_name)::varchar                 as product_name,

        -- Standardize category: trim whitespace, convert to title case
        -- so 'ELECTRONICS', 'electronics', 'Electronics' all become 'Electronics'
        initcap(trim(lower(category)))::varchar     as category,

        unit_price::decimal(18,2)                   as unit_price_original,
        currency::varchar(3)                        as currency_original,

        -- Normalize price to USD for consistent downstream calculations
        {{ currency_to_usd('unit_price', 'currency') }} as unit_price_usd,

        -- Audit
        ingestion_ts,
        source_file,
        current_timestamp()                         as cleaned_at

    from source

)

select * from standardized
