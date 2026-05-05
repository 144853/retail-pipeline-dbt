{#
    Model: br_customers
    Layer: Bronze
    Purpose:
        Ingests raw customer master data into the bronze layer with audit columns.
        Preserves the source schema as-is for downstream SCD2 processing.
    Inputs:
        - source('raw_retail', 'customers')
    Outputs:
        - bronze.br_customers — one row per customer (latest version)
    Idempotency:
        Incremental MERGE on customer_id. Re-running with the same source data
        updates existing rows (address changes) without creating duplicates.
    Partition / Cluster Strategy:
        None at bronze. Silver layer applies SCD2 via snapshot.
#}

{{
    config(
        materialized = 'incremental',
        unique_key   = 'customer_id',
        incremental_strategy = 'merge',
        on_schema_change = 'sync_all_columns'
    )
}}

select
    -- Primary key
    customer_id,

    -- Attributes
    first_name,
    last_name,
    email,

    -- Address fields — tracked for SCD2 downstream
    address,
    city,
    state,
    zip,

    -- Temporal
    signup_date,

    -- Source metadata
    _loaded_at,

    -- Audit columns
    {{ audit_columns() }}

from {{ source('raw_retail', 'customers') }}

{% if is_incremental() %}
    -- Only ingest rows that arrived after our last load
    where _loaded_at > (select max(_loaded_at) from {{ this }})
{% endif %}
