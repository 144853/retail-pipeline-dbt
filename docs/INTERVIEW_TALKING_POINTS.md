# Interview Talking Points

Structured notes for discussing this project in a data engineering interview. Written to demonstrate depth of understanding, not just awareness.

---

## 3 things beginners miss

### 1. Incremental models need explicit unique_key and deduplication

A common mistake: configuring `materialized: incremental` without setting `unique_key`. dbt defaults to `append` mode, which means re-processed records create duplicates. This is insidious because it does not error -- your row counts just silently grow.

In this pipeline, every incremental model declares `unique_key` and the bronze layer adds an explicit `row_number()` dedup step. The dedup happens at ingestion time because the source CSV files are full extracts containing historical duplicates (e.g., CUST002 appears twice with different addresses).

**What to say:** "I always set `unique_key` and `on_schema_change: sync_all_columns` on incremental models. The first prevents silent duplication, the second handles upstream schema drift without manual migration steps."

### 2. Snowflake's cluster_by is not indexing -- it is micro-partition organization

Beginners often confuse `cluster_by` with creating an index. Snowflake has no user-managed indexes. `cluster_by` defines a clustering key that Snowflake's Automatic Clustering service uses to reorganize micro-partitions in the background. The benefit is query pruning: when you filter on a clustered column, Snowflake skips entire micro-partitions.

The important nuance: clustering costs credits (background maintenance) and only pays off on tables above roughly 1 TB. For smaller tables, Snowflake's natural insertion-order clustering is usually sufficient.

**What to say:** "I use `cluster_by` on large fact tables where I know the dominant query filter pattern -- typically date + a high-cardinality dimension like store_id. I would not cluster a 10 GB table because the maintenance cost exceeds the pruning benefit."

### 3. dbt tests are not optional -- they are the contract between layers

Many beginners treat `dbt test` as a nice-to-have. In practice, tests are the only mechanism that prevents bad data from propagating downstream. This pipeline uses three test tiers:

- **Schema tests** (unique, not_null, relationships) catch structural violations.
- **dbt_expectations** assertions catch statistical anomalies and pattern violations.
- **Singular SQL tests** validate business rules that span multiple tables.

The graduated severity model (`warn` vs `error`, with thresholds like `warn_if: >5, error_if: >50`) prevents alert fatigue while still catching regressions.

**What to say:** "I design tests at the boundary between layers. Bronze tests validate structural integrity. Silver tests validate data quality. Gold tests validate business logic correctness. A test failure at any layer blocks downstream processing."

---

## 1 trade-off I made and why

### Gold models as full-table rebuilds instead of incremental

Gold-layer aggregates (`agg_daily_sales`, `agg_customer_lifetime_value`) are materialized as `table` rather than `incremental`. This means every `dbt run` rebuilds them from scratch.

**Why this is defensible:**
- Aggregates use window functions (`sum() over`, `datediff`) that reference the entire history. An incremental approach would need to re-aggregate affected partitions, which adds complexity without clear performance gains at this scale.
- Gold tables are small (thousands of rows, not millions). Full rebuild takes seconds on an XS warehouse.
- Full rebuilds eliminate the risk of incremental drift -- a category where aggregated totals gradually diverge from the source due to edge cases in the merge logic.

**When I would change this:**
If the gold layer grew to millions of rows or the pipeline needed sub-minute latency, I would switch to incremental aggregation with a partition-based merge strategy, accepting the added complexity.

**What to say:** "I chose full rebuilds for gold because the aggregation logic involves historical window functions and the tables are small enough that rebuild cost is negligible. The simplicity gain outweighs the compute cost. I would revisit this trade-off if the gold layer exceeded 10 million rows."

---

## 2 questions I would ask the interviewer

### 1. "How does your team handle schema drift from upstream sources?"

This reveals maturity:
- **Junior answer:** "We update the model when it breaks."
- **Mid-level:** "We have a CI check that catches new columns."
- **Senior:** "We use `on_schema_change: sync_all_columns` or a schema registry, combined with contract tests and alerting on column-level lineage changes."

Asking this shows you have dealt with the problem and want to understand their approach.

### 2. "What is your dbt testing strategy -- do you gate deployments on test results?"

This reveals whether the team treats dbt tests as first-class artifacts or afterthoughts. A strong answer involves:
- Tests blocking CI/CD pipelines
- Severity tiering (warn vs error)
- Data freshness checks (`dbt source freshness`)
- SLA-based alerting on test failures

If they do not gate deployments on tests, that is a signal about data quality culture -- not necessarily a red flag, but a growth opportunity you could lead.

---

## 3 next-sprint extensions

### 1. dbt source freshness monitoring

Add `freshness` blocks to source definitions:

```yaml
sources:
  - name: raw
    freshness:
      warn_after: {count: 6, period: hour}
      error_after: {count: 24, period: hour}
    loaded_at_field: _loaded_at
```

Run `dbt source freshness` in CI and alert on stale sources. This catches silent upstream failures before they cause missing data in dashboards.

### 2. Slim CI with state-based selection

Currently, CI runs the full pipeline. With `dbt run --select state:modified+`, dbt only runs models that changed since the last successful run (plus their downstream dependents). This requires:
- Storing `manifest.json` from production runs in S3 or a shared artifact store
- Passing `--state` to the CI dbt invocation

Expected impact: CI run time drops from minutes to seconds on most PRs.

### 3. Snowflake Dynamic Tables for near-real-time gold layer

Replace gold-layer `table` materializations with Snowflake Dynamic Tables, which automatically refresh when upstream data changes. This eliminates the need for scheduled `dbt run` for the gold layer while keeping bronze/silver as dbt-managed incremental models.

Trade-off: Dynamic Tables are Snowflake-proprietary and not managed by dbt, so you lose lineage visibility in the dbt DAG for those models. A hybrid approach (dbt for bronze/silver, Dynamic Tables for gold) requires clear documentation of the boundary.
