{#
    Model: slv_customers_scd2
    Layer: Silver
    Purpose:
        Exposes the SCD Type 2 customer dimension by referencing the
        customers_snapshot. Each row is one version of a customer record,
        with valid_from / valid_to and an is_current flag.
    Inputs:
        - ref('customers_snapshot') — dbt snapshot with SCD2 history
    Outputs:
        - silver.slv_customers_scd2 — full history of customer address changes
    Idempotency:
        Materialized as view (or table rebuild). The snapshot handles
        SCD2 bookkeeping; this model simply reshapes and renames for
        downstream consumption.
    Partition / Cluster Strategy:
        No clustering needed — gold models filter on is_current = true
        which is highly selective.
#}

{{
    config(
        materialized = 'table'
    )
}}

select
    customer_id,
    first_name,
    last_name,
    email,
    address,
    city,
    state,
    zip,
    signup_date,

    -- SCD2 metadata from the snapshot
    dbt_valid_from                              as valid_from,
    dbt_valid_to                                as valid_to,

    -- Convenience flag: true when this is the active record.
    -- Gold models join on is_current = true to get the latest address.
    case
        when dbt_valid_to is null then true
        else false
    end                                         as is_current,

    -- Snapshot surrogate key for dedup safety
    dbt_scd_id                                  as scd_id,
    dbt_updated_at                              as updated_at

from {{ ref('customers_snapshot') }}
