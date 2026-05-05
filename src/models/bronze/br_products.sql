{#
    Model: br_products
    Layer: Bronze
    Purpose:
        Ingests raw product catalog data into the bronze layer with audit columns.
        Product prices and categories are cleaned in the silver layer.
    Inputs:
        - source('raw_retail', 'products')
    Outputs:
        - bronze.br_products — one row per product SKU
    Idempotency:
        Incremental MERGE on product_id. Upsert semantics ensure price
        updates overwrite prior values without duplicating rows.
    Partition / Cluster Strategy:
        None at bronze. Silver layer clusters by product_id.
#}

{{
    config(
        materialized = 'incremental',
        unique_key   = 'product_id',
        incremental_strategy = 'merge',
        on_schema_change = 'sync_all_columns'
    )
}}

select
    -- Primary key
    product_id,

    -- Attributes
    product_name,
    category,
    unit_price,
    currency,

    -- Source metadata
    _loaded_at,

    -- Audit columns
    {{ audit_columns() }}

from {{ source('raw_retail', 'products') }}

{% if is_incremental() %}
    -- Only ingest rows newer than the latest already in bronze
    where _loaded_at > (select max(_loaded_at) from {{ this }})
{% endif %}
