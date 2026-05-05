{#
    Snapshot: customers_snapshot
    Purpose:
        Tracks SCD Type 2 changes to customer address fields (address,
        city, state, zip). When any of these columns change between runs,
        dbt closes the old record (sets dbt_valid_to) and inserts a new
        version.
    Inputs:
        - ref('br_customers') — bronze customer master
    Outputs:
        - snapshots.customers_snapshot — full history with SCD2 metadata
    Idempotency:
        dbt snapshots are inherently idempotent. Running the snapshot
        multiple times with the same source data produces no new records.
    Strategy:
        check strategy — compares the listed columns each run.
        Preferred over timestamp strategy because the source system
        does not reliably update a modified_at column on address changes.
#}

{% snapshot customers_snapshot %}

{{
    config(
        target_schema  = 'snapshots',
        unique_key     = 'customer_id',
        strategy       = 'check',
        check_cols     = ['address', 'city', 'state', 'zip']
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
    ingestion_ts,
    -- Include _loaded_at so the snapshot has a reference timestamp
    _loaded_at
from {{ ref('br_customers') }}

{% endsnapshot %}
