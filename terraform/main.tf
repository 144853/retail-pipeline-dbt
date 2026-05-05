# ──────────────────────────────────────────────────────────────────────────────
# retail-pipeline-dbt / Terraform
# Provisions Snowflake objects required by the dbt pipeline.
# ──────────────────────────────────────────────────────────────────────────────

locals {
  common_tags = {
    Project   = "retail-pipeline-dbt"
    Owner     = var.owner
    Env       = var.environment
    ManagedBy = "terraform"
  }

  schemas = ["BRONZE", "SILVER", "GOLD"]
}

# ──────────────────────────────────────────────────────────────
# Database
# ──────────────────────────────────────────────────────────────

resource "snowflake_database" "retail" {
  name    = var.database_name
  comment = "Retail analytics database (${var.environment}) managed by Terraform"

  data_retention_time_in_days = var.environment == "prod" ? 14 : 1
}

# ──────────────────────────────────────────────────────────────
# Schemas — bronze / silver / gold
# ──────────────────────────────────────────────────────────────

resource "snowflake_schema" "layers" {
  for_each = toset(local.schemas)

  database = snowflake_database.retail.name
  name     = each.value
  comment  = "${each.value} layer — ${local.common_tags.ManagedBy}"

  data_retention_time_in_days = var.environment == "prod" ? 14 : 1
}

# ──────────────────────────────────────────────────────────────
# Warehouse
# ──────────────────────────────────────────────────────────────

resource "snowflake_warehouse" "transform" {
  name           = "${var.database_name}_WH"
  comment        = "dbt transformation warehouse (${var.environment})"
  warehouse_size = var.warehouse_size

  auto_suspend                  = 60
  auto_resume                   = true
  initially_suspended           = true
  enable_query_acceleration      = false
  statement_timeout_in_seconds   = 3600
}

# ──────────────────────────────────────────────────────────────
# Role + grants
# ──────────────────────────────────────────────────────────────

resource "snowflake_role" "transformer" {
  name    = "${var.database_name}_TRANSFORMER"
  comment = "dbt service role for ${var.environment}"
}

# Grant usage on the warehouse
resource "snowflake_grant_privileges_to_account_role" "wh_usage" {
  account_role_name = snowflake_role.transformer.name
  privileges        = ["USAGE", "OPERATE"]

  on_account_object {
    object_type = "WAREHOUSE"
    object_name = snowflake_warehouse.transform.name
  }
}

# Grant usage on the database
resource "snowflake_grant_privileges_to_account_role" "db_usage" {
  account_role_name = snowflake_role.transformer.name
  privileges        = ["USAGE"]

  on_account_object {
    object_type = "DATABASE"
    object_name = snowflake_database.retail.name
  }
}

# Read-only on RAW schema (upstream landing zone, managed outside this project)
resource "snowflake_grant_privileges_to_account_role" "raw_read" {
  account_role_name = snowflake_role.transformer.name
  privileges        = ["USAGE"]

  on_schema {
    schema_name = "\"${snowflake_database.retail.name}\".\"RAW\""
  }

  depends_on = [snowflake_database.retail]
}

resource "snowflake_grant_privileges_to_account_role" "raw_select" {
  account_role_name = snowflake_role.transformer.name
  privileges        = ["SELECT"]

  on_schema_object {
    future {
      object_type_plural = "TABLES"
      in_schema          = "\"${snowflake_database.retail.name}\".\"RAW\""
    }
  }

  depends_on = [snowflake_database.retail]
}

# Full privileges on BRONZE / SILVER / GOLD schemas
resource "snowflake_grant_privileges_to_account_role" "layer_all" {
  for_each = toset(local.schemas)

  account_role_name = snowflake_role.transformer.name
  privileges        = ["USAGE", "CREATE TABLE", "CREATE VIEW", "CREATE STAGE"]

  on_schema {
    schema_name = "\"${snowflake_database.retail.name}\".\"${each.value}\""
  }

  depends_on = [snowflake_schema.layers]
}

resource "snowflake_grant_privileges_to_account_role" "layer_future_tables" {
  for_each = toset(local.schemas)

  account_role_name = snowflake_role.transformer.name
  all_privileges    = true

  on_schema_object {
    future {
      object_type_plural = "TABLES"
      in_schema          = "\"${snowflake_database.retail.name}\".\"${each.value}\""
    }
  }

  depends_on = [snowflake_schema.layers]
}

resource "snowflake_grant_privileges_to_account_role" "layer_future_views" {
  for_each = toset(local.schemas)

  account_role_name = snowflake_role.transformer.name
  all_privileges    = true

  on_schema_object {
    future {
      object_type_plural = "VIEWS"
      in_schema          = "\"${snowflake_database.retail.name}\".\"${each.value}\""
    }
  }

  depends_on = [snowflake_schema.layers]
}

# ──────────────────────────────────────────────────────────────
# Service account (dbt CI user)
# ──────────────────────────────────────────────────────────────

resource "snowflake_user" "dbt_service" {
  name              = "${var.database_name}_DBT_SVC"
  login_name        = "${var.database_name}_DBT_SVC"
  comment           = "dbt CI service account (${var.environment})"
  default_warehouse = snowflake_warehouse.transform.name
  default_role      = snowflake_role.transformer.name
  default_namespace = "${snowflake_database.retail.name}.BRONZE"

  # Password set via env var at apply time — never hard-code
  password = var.dbt_service_password

  must_change_password = false
}

resource "snowflake_grant_privileges_to_account_role" "svc_role_grant" {
  account_role_name = snowflake_role.transformer.name
  privileges        = ["USAGE"]

  on_account_object {
    object_type = "ROLE"
    object_name = snowflake_role.transformer.name
  }
}

resource "snowflake_role_grants" "transformer_to_svc" {
  role_name = snowflake_role.transformer.name
  users     = [snowflake_user.dbt_service.name]
}

# ──────────────────────────────────────────────────────────────
# Storage integration + external stage (S3 CSV landing)
# ──────────────────────────────────────────────────────────────

resource "snowflake_storage_integration" "s3_csv" {
  name                      = "${var.database_name}_S3_INTEGRATION"
  comment                   = "S3 integration for CSV landing (${var.environment})"
  type                      = "EXTERNAL_STAGE"
  storage_provider           = "S3"
  storage_allowed_locations  = [var.s3_landing_path]
  storage_aws_role_arn       = var.s3_iam_role_arn
  enabled                    = true
}

resource "snowflake_stage" "csv_landing" {
  database            = snowflake_database.retail.name
  schema              = "BRONZE"
  name                = "CSV_LANDING"
  comment             = "External stage pointing to S3 CSV bucket"
  storage_integration = snowflake_storage_integration.s3_csv.name
  url                 = var.s3_landing_path

  file_format = "TYPE = CSV FIELD_OPTIONALLY_ENCLOSED_BY = '\"' SKIP_HEADER = 1 NULL_IF = ('', 'NULL', 'null')"

  depends_on = [snowflake_schema.layers]
}

# ──────────────────────────────────────────────────────────────
# Optional: Snowflake task for downstream triggers
# ──────────────────────────────────────────────────────────────

resource "snowflake_task" "post_dbt_refresh" {
  count = var.enable_downstream_task ? 1 : 0

  database  = snowflake_database.retail.name
  schema    = "GOLD"
  name      = "POST_DBT_REFRESH"
  comment   = "Placeholder task that fires after dbt run completes"
  warehouse = snowflake_warehouse.transform.name
  schedule  = "USING CRON 0 6 * * * UTC"
  enabled   = false

  sql_statement = "CALL SYSTEM$LOG('post_dbt_refresh: triggered')"

  depends_on = [snowflake_schema.layers]
}

# ──────────────────────────────────────────────────────────────
# Tags
# ──────────────────────────────────────────────────────────────

resource "snowflake_tag" "project_tags" {
  for_each = local.common_tags

  database = snowflake_database.retail.name
  schema   = "BRONZE"
  name     = each.key
  comment  = "Governance tag: ${each.key}"

  allowed_values = each.key == "ManagedBy" ? ["terraform", "manual"] : []

  depends_on = [snowflake_schema.layers]
}

resource "snowflake_tag_association" "db_tags" {
  for_each = local.common_tags

  object_identifier {
    name = snowflake_database.retail.name
  }

  object_type = "DATABASE"
  tag_id      = snowflake_tag.project_tags[each.key].id
  tag_value   = each.value
}
