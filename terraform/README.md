# Terraform -- Snowflake Infrastructure for retail-pipeline-dbt

This module provisions every Snowflake object the dbt pipeline needs:

| Resource | Purpose |
|---|---|
| Database | `RETAIL_DB` (configurable) with time-travel retention |
| Schemas | BRONZE, SILVER, GOLD -- one per medallion layer |
| Warehouse | XS, auto-suspend 60 s, auto-resume |
| Role | `RETAIL_DB_TRANSFORMER` with least-privilege grants |
| Service user | `RETAIL_DB_DBT_SVC` for CI runners |
| Storage integration | S3-backed for CSV landing |
| External stage | `BRONZE.CSV_LANDING` |
| Tags | Project, Owner, Env, ManagedBy on the database |
| Task (optional) | `GOLD.POST_DBT_REFRESH` for downstream triggers |

## Deploy in 5 steps

```bash
# 1. Export credentials (never hard-code)
export SNOWFLAKE_ACCOUNT="xy12345.us-east-1"
export SNOWFLAKE_USER="ADMIN_USER"
export SNOWFLAKE_PASSWORD="<secret>"
export TF_VAR_dbt_service_password="<svc-password>"

# 2. Copy and edit variables
cp terraform.tfvars.example terraform.tfvars
$EDITOR terraform.tfvars

# 3. Initialize
terraform init

# 4. Review the plan
terraform plan -out=tfplan

# 5. Apply
terraform apply tfplan
```

## Credentials via environment variables

The Snowflake provider reads `SNOWFLAKE_ACCOUNT`, `SNOWFLAKE_USER`, and
`SNOWFLAKE_PASSWORD` from the environment automatically. The dbt service
account password is passed as `TF_VAR_dbt_service_password`. This keeps
secrets out of version control entirely.

In CI (GitHub Actions), store these as repository secrets and inject them
in the workflow environment block.

## Estimated cost

Snowflake charges are usage-based. With an XS warehouse that auto-suspends
after 60 seconds of inactivity, expect:

| Item | Estimate |
|---|---|
| Warehouse (XS, ~1 credit/hr) | $2-4/hr of active compute |
| Storage (1 TB hot) | ~$23/mo on-demand |
| Time-travel (14-day prod) | Marginal storage overhead |
| Serverless task (if enabled) | $0 when disabled |

For a dev/demo workload running a few minutes per day, monthly cost is
typically under $10. Production cost depends on data volume and schedule
frequency.

## Tear down

```bash
terraform destroy
```

This removes all Snowflake objects created by this module. Data in the
database will be lost -- export anything you need first.
