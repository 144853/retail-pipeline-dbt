# retail-pipeline-dbt

End-to-end retail analytics pipeline built with **dbt-core 1.8** on **Snowflake**, following the **medallion architecture** (Bronze - Silver - Gold). Infrastructure provisioned with **Terraform**.

## Why this exists

This project demonstrates a production-grade data transformation pipeline suitable for a mid-size retail company ingesting point-of-sale data from multiple store locations. It covers the full lifecycle: raw ingestion, data quality enforcement, business logic, and presentation-layer aggregates ready for BI dashboards.

The design prioritizes idempotent incremental loads, SCD Type 2 tracking for slowly-changing dimensions, and a clean separation between infrastructure-as-code and transformation logic.

## Stack at a glance

| Layer | Tool | Version |
|---|---|---|
| Transformation | dbt-core | 1.8 |
| Warehouse | Snowflake | Enterprise |
| Infrastructure | Terraform | >= 1.8 |
| Testing | dbt test + dbt_expectations | -- |
| Linting | sqlfluff, ruff | -- |
| CI/CD | GitHub Actions | -- |

## Quickstart

```bash
# 1. Create a virtual environment and install dependencies
make setup

# 2. Copy and configure profiles
cp src/profiles.yml.example ~/.dbt/profiles.yml
# Edit with your Snowflake credentials

# 3. Validate the project compiles
cd src && dbt parse

# 4. Run the pipeline
make run-local
```

## Repository map

```
retail-pipeline-dbt/
  README.md                 -- you are here
  src/
    dbt_project.yml         -- dbt project configuration
    profiles.yml.example    -- credential template (never commit real profiles)
    packages.yml            -- dbt_utils, dbt_expectations
    models/
      bronze/               -- raw ingestion, 1:1 source mirrors
      silver/               -- cleaned, typed, deduplicated
      gold/                 -- business aggregates, star-schema facts/dims
    snapshots/              -- SCD Type 2 via dbt snapshots
    macros/                 -- generate_schema_name, incremental helpers
    tests/                  -- custom data tests
    seeds/                  -- lookup/reference data
  terraform/
    main.tf                 -- Snowflake database, warehouse, roles, stage
    variables.tf            -- configurable inputs
    outputs.tf              -- values consumed by CI
    backend.tf              -- local (S3 commented out)
    versions.tf             -- provider pins
  data/
    sample/                 -- CSV fixtures for local development
  docs/
    ARCHITECTURE.md         -- medallion design, incremental strategy
    DATA_MODEL.md           -- table schemas and column descriptions
    DEPLOYMENT.md           -- step-by-step deploy guide
    INTERVIEW_TALKING_POINTS.md
  .github/workflows/
    ci.yml                  -- lint, compile, validate, docs
  Makefile                  -- developer shortcuts
  pyproject.toml            -- Python dependency pins
  .pre-commit-config.yaml   -- hooks for sqlfluff, ruff, terraform fmt
  .gitignore
  LICENSE
```

## Interview points

This repo is designed to surface real-world engineering decisions in a technical interview:

- **Incremental models with `on_schema_change: sync_all_columns`** -- handles upstream schema drift without manual migration.
- **Medallion via dbt model layering** -- no custom orchestrator, just dbt's DAG.
- **Terraform for Snowflake RBAC** -- least-privilege role with future grants so new tables inherit permissions automatically.
- **SCD Type 2 via dbt snapshots** -- tracks customer address changes over time without custom merge logic.
- **cluster_by as Snowflake's micro-partition optimization** -- analogous to Z-Order in Databricks; declared in model config.

See [docs/INTERVIEW_TALKING_POINTS.md](docs/INTERVIEW_TALKING_POINTS.md) for a deeper breakdown.

## Author

**Priya** -- Data Engineer
