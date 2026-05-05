# Deployment Guide

Step-by-step instructions to deploy the retail-pipeline-dbt project from scratch.

---

## Prerequisites

| Tool | Version | Install |
|---|---|---|
| Python | >= 3.10 | [python.org](https://python.org) or `brew install python` |
| dbt-core + dbt-snowflake | 1.8.x | Installed via `make setup` |
| Terraform | >= 1.8 | [terraform.io](https://developer.hashicorp.com/terraform/install) or `brew install terraform` |
| Snowflake account | Enterprise or higher | [signup](https://signup.snowflake.com/) |
| AWS account (optional) | For S3 stage | Only needed if using external stage ingestion |

## 1. Clone and install

```bash
git clone <repo-url> && cd retail-pipeline-dbt
make setup
```

This creates a Python virtual environment at `.venv/`, installs `dbt-snowflake==1.8.3` and linting tools, and runs `dbt deps` to fetch packages.

## 2. Configure profiles.yml

```bash
cp src/profiles.yml.example ~/.dbt/profiles.yml
```

Edit `~/.dbt/profiles.yml` and set environment variables or replace the Jinja placeholders:

```bash
export SNOWFLAKE_ACCOUNT="xy12345.us-east-1"
export SNOWFLAKE_USER="your_user"
export SNOWFLAKE_PASSWORD="your_password"
export SNOWFLAKE_DATABASE="RETAIL_DB"
export SNOWFLAKE_WAREHOUSE="RETAIL_DB_WH"
export SNOWFLAKE_ROLE="RETAIL_DB_TRANSFORMER"
```

Verify connectivity:

```bash
cd src && dbt debug
```

You should see "All checks passed!" with a successful Snowflake connection.

## 3. Deploy Terraform infrastructure

```bash
cd terraform

# Set provider credentials
export SNOWFLAKE_ACCOUNT="xy12345.us-east-1"
export SNOWFLAKE_USER="ACCOUNTADMIN_USER"
export SNOWFLAKE_PASSWORD="admin_password"
export TF_VAR_dbt_service_password="svc_password_here"

# Copy and customize variables
cp terraform.tfvars.example terraform.tfvars
$EDITOR terraform.tfvars

# Init, plan, apply
terraform init
terraform plan -out=tfplan
terraform apply tfplan
```

After apply, Terraform outputs the database name, warehouse name, role name, and stage name. Use these to populate your dbt profile if you chose non-default names.

**Order matters:** Terraform must run before dbt because dbt expects the database, schemas, warehouse, and role to already exist.

## 4. Run the dbt pipeline

### First run (full refresh)

```bash
cd src

# Install dbt packages
dbt deps

# Seed reference data (if any)
dbt seed

# Run snapshots (SCD2 for customers)
dbt snapshot

# Run all models
dbt run

# Run all tests
dbt test
```

### Subsequent runs (incremental)

```bash
cd src
dbt snapshot && dbt run && dbt test
```

Or use the Makefile shortcut:

```bash
make run-local
```

### Full refresh (when needed)

```bash
dbt run --full-refresh
```

Use this after schema changes, after fixing a bug in an incremental model, or as a periodic reconciliation.

## 5. Generate and serve documentation

```bash
cd src
dbt docs generate
dbt docs serve --port 8080
```

Open `http://localhost:8080` to browse the auto-generated data lineage graph and model documentation.

## 6. CI/CD (GitHub Actions)

The `.github/workflows/ci.yml` pipeline runs on every push and pull request:

1. **Lint** -- sqlfluff (SQL) and ruff (Python macros/tests)
2. **Compile** -- `dbt parse` and `dbt compile` to catch syntax errors
3. **Terraform validate** -- `terraform fmt -check` and `terraform validate`
4. **Docs** -- `dbt docs generate` to verify catalog builds

To enable the workflow, add these GitHub repository secrets:

| Secret | Value |
|---|---|
| `SNOWFLAKE_ACCOUNT` | Account identifier |
| `SNOWFLAKE_USER` | Service account login |
| `SNOWFLAKE_PASSWORD` | Service account password |
| `SNOWFLAKE_DATABASE` | Target database name |
| `SNOWFLAKE_WAREHOUSE` | Warehouse name |
| `SNOWFLAKE_ROLE` | Transformer role |

## Tear down

```bash
# Remove Snowflake objects
cd terraform && terraform destroy

# Remove local artifacts
make clean
```

---

## Troubleshooting

**`dbt debug` fails with "connection refused"**
Check that `SNOWFLAKE_ACCOUNT` includes the region suffix (e.g., `xy12345.us-east-1`). Snowflake deprecated the legacy account format.

**Incremental model adds duplicate rows**
Verify the `unique_key` is set in the model config. Without it, dbt appends instead of merging.

**Terraform errors on `snowflake_role_grants`**
The ACCOUNTADMIN role must be used for the Terraform provider. The transformer role does not have permission to grant itself.

**`sqlfluff lint` fails on Jinja**
sqlfluff's Jinja templater can struggle with complex macros. Use `-- noqa` comments sparingly for false positives, and prefer the `dbt` templater (`sqlfluff lint --templater dbt`).
