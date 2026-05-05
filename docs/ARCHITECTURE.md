# Architecture

## Medallion via dbt model layering

The pipeline implements a three-layer medallion architecture entirely through dbt's model directory structure and `dbt_project.yml` configuration. There is no external orchestrator deciding which layer runs first -- dbt's DAG resolves execution order from `ref()` dependencies.

```
S3 CSV files
    |
    v
[External Stage: BRONZE.CSV_LANDING]
    |
    v
Bronze models (incremental, 1:1 source mirror)
    |   - Deduplication via row_number() over source PK
    |   - Metadata columns: _loaded_at, _source_file
    |
    v
Silver models (incremental, cleaned + typed)
    |   - Data type casting and standardization
    |   - Date normalization (multiple input formats)
    |   - Currency conversion to a single base (USD)
    |   - Null handling with coalesce defaults
    |   - Referential integrity tests (relationships)
    |
    v
Gold models (table, business aggregates)
    |   - dim_customers, dim_products
    |   - fct_sales (grain: one row per transaction line)
    |   - agg_daily_sales, agg_customer_lifetime_value
    |
    v
BI / Analytics consumers
```

### Why layering matters

Each layer has a single responsibility:

| Layer | Materialization | Concern |
|---|---|---|
| Bronze | Incremental | Faithful source copy. No business logic. Append-only with dedup. |
| Silver | Incremental | Data quality. Type safety. Normalization. This is where bad data gets rejected or flagged. |
| Gold | Table (full rebuild) | Business semantics. Aggregation. Star schema for BI. |

Gold models are materialized as `table` rather than `incremental` because they are aggregates with complex window functions. The full rebuild cost is low (seconds on XS warehouse) and eliminates the risk of incremental drift in aggregated metrics.

## Incremental models

Bronze and silver models use dbt's `incremental` materialization with the `merge` strategy (Snowflake default). The incremental predicate filters on a high-watermark timestamp:

```sql
{% if is_incremental() %}
  where _loaded_at > (select max(_loaded_at) from {{ this }})
{% endif %}
```

Key configuration in `dbt_project.yml`:

```yaml
+on_schema_change: sync_all_columns
```

This tells dbt to automatically add new columns from the source and backfill NULLs, rather than failing or silently ignoring schema drift. This is critical for real retail data where upstream POS systems add fields without notice.

### Handling late-arriving data

The high-watermark approach does not naturally re-process rows that arrive late but have an older timestamp. Two mitigations are in place:

1. **`_loaded_at`** is set to `current_timestamp()` at ingestion time, not the business event time. Late arrivals still have a fresh `_loaded_at`.
2. A periodic `dbt run --full-refresh` can be scheduled weekly in production to reconcile any edge cases.

## cluster_by as Snowflake's Z-Order equivalent

Snowflake does not support explicit Z-Ordering like Databricks Delta Lake. Instead, it exposes `cluster_by` in DDL, which defines the clustering key for automatic micro-partition reorganization.

In dbt, this is set via model config:

```sql
{{ config(
    materialized='incremental',
    cluster_by=['transaction_date', 'store_id']
) }}
```

Snowflake's Automatic Clustering service then reorganizes micro-partitions in the background to co-locate rows with similar clustering-key values. The effect is the same as Z-Order: range queries and equality filters on clustered columns skip irrelevant micro-partitions via pruning.

**When to use it:** Tables above ~1 TB where query patterns consistently filter on specific columns. For this demo dataset, `cluster_by` is declared for documentation purposes but has no measurable impact at small scale.

## Snapshot-based SCD Type 2

Customer dimension changes (e.g., address updates) are tracked using dbt snapshots with the `timestamp` strategy:

```sql
{% snapshot snp_customers %}
  {{ config(
      target_schema='snapshots',
      unique_key='customer_id',
      strategy='timestamp',
      updated_at='_loaded_at',
  ) }}
  select * from {{ source('raw', 'customers') }}
{% endsnapshot %}
```

dbt manages `dbt_valid_from`, `dbt_valid_to`, and `dbt_scd_id` columns automatically. The gold `dim_customers` model joins the snapshot to produce the current-state view while preserving the full history in the snapshot table.

### Why timestamp strategy over check strategy

- **check** compares every column on every run -- expensive on wide tables.
- **timestamp** only compares the `updated_at` column and is O(1) per row.
- The trade-off: timestamp requires the source to reliably update a modification timestamp. In this pipeline, `_loaded_at` serves that purpose because the bronze layer re-ingests the full source file and the dedup logic preserves the latest record.

## dbt test framework

Tests are organized in three tiers:

### 1. Schema tests (YAML-defined)

Declared in `schema.yml` alongside model definitions:

- `unique` and `not_null` on primary keys
- `accepted_values` on categorical columns (e.g., currency codes)
- `relationships` for referential integrity between layers

### 2. dbt_expectations (package)

Used for statistical and pattern-based assertions:

- `expect_column_values_to_be_between` for price ranges
- `expect_column_values_to_match_regex` for ID formats (e.g., `CUST\d{3}`)
- `expect_table_row_count_to_be_between` as a smoke test for data volume

### 3. Custom singular tests

SQL files in `tests/` for business-rule validation:

- Total revenue reconciliation between silver and gold
- No future-dated transactions
- No orphaned transactions (customer_id exists in dim_customers)

### Test execution order

Tests run after the models they reference, enforced by dbt's DAG. In CI, `dbt test` is a blocking gate -- a failure prevents deployment.

### Severity levels

- **error** (default): Pipeline fails, alerting triggers.
- **warn**: Logged but non-blocking. Used for known data quality issues being tracked for remediation (e.g., a small percentage of transactions with NULL unit_price from a legacy POS system).

```yaml
tests:
  - not_null:
      column_name: unit_price
      config:
        severity: warn
        warn_if: ">5"
        error_if: ">50"
```

This graduated severity approach prevents alert fatigue while still catching regressions.
