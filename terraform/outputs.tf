# ──────────────────────────────────────────────────────────────────────────────
# Outputs — surfaced to CI and other callers
# ──────────────────────────────────────────────────────────────────────────────

output "database_name" {
  description = "Name of the provisioned Snowflake database"
  value       = snowflake_database.retail.name
}

output "warehouse_name" {
  description = "Name of the provisioned Snowflake warehouse"
  value       = snowflake_warehouse.transform.name
}

output "role_name" {
  description = "Name of the dbt transformer role"
  value       = snowflake_role.transformer.name
}

output "stage_name" {
  description = "Fully-qualified name of the external CSV landing stage"
  value       = "${snowflake_database.retail.name}.BRONZE.${snowflake_stage.csv_landing.name}"
}

output "service_user" {
  description = "Login name of the dbt CI service account"
  value       = snowflake_user.dbt_service.login_name
}

output "storage_integration_name" {
  description = "Name of the S3 storage integration"
  value       = snowflake_storage_integration.s3_csv.name
}
