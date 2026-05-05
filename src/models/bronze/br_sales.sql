{#
    Model: br_sales
    Layer: Bronze
    Purpose:
        Ingests raw sales transactions from the landing zone into the bronze layer.
        Adds audit columns (ingestion_ts, source_file) for lineage tracking.
    Inputs:
        - source('raw_retail', 'sales_transactions')
    Outputs:
        - bronze.br_sales — one row per transaction line item
    Idempotency:
        Incremental MERGE on transaction_id ensures re-processing the same
        source data does not create duplicates. The unique_key guarantees
        upsert semantics.
    Partition / Cluster Strategy:
        No explicit clustering at bronze — data lands in ingestion order.
        Downstream silver models apply clustering for query performance.
#}

{{
    config(
        materialized = 'incremental',
        unique_key   = 'transaction_id',
        incremental_strategy = 'merge',
        on_schema_change = 'sync_all_columns'
    )
}}

select
    -- Primary key
    transaction_id,

    -- Foreign keys
    customer_id,
    product_id,
    store_id,

    -- Measures
    quantity,
    unit_price,
    currency,

    -- Temporal
    transaction_date,

    -- Source metadata carried forward for lineage
    _loaded_at,

    -- Audit columns: when this row entered bronze and which file it came from
    {{ audit_columns() }}

from {{ source('raw_retail', 'sales_transactions') }}

{% if is_incremental() %}
    -- Only pull rows newer than the latest already ingested.
    -- Uses _loaded_at because transaction_date could be backdated.
    where _loaded_at > (select max(_loaded_at) from {{ this }})
{% endif %}
