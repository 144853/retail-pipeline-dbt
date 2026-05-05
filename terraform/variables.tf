# ──────────────────────────────────────────────────────────────────────────────
# Input variables
# ──────────────────────────────────────────────────────────────────────────────

variable "snowflake_account" {
  description = "Snowflake account identifier (e.g. xy12345.us-east-1)"
  type        = string
}

variable "snowflake_region" {
  description = "Snowflake region slug, used only when the provider needs it"
  type        = string
  default     = "us-east-1"
}

variable "environment" {
  description = "Deployment environment: dev | staging | prod"
  type        = string
  default     = "dev"

  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "environment must be one of: dev, staging, prod."
  }
}

variable "owner" {
  description = "Team or individual responsible for this stack"
  type        = string
  default     = "data-engineering"
}

variable "database_name" {
  description = "Name of the Snowflake database to create"
  type        = string
  default     = "RETAIL_DB"
}

variable "warehouse_size" {
  description = "Snowflake warehouse T-shirt size"
  type        = string
  default     = "XSMALL"

  validation {
    condition     = contains(["XSMALL", "SMALL", "MEDIUM", "LARGE", "XLARGE"], var.warehouse_size)
    error_message = "warehouse_size must be a valid Snowflake size."
  }
}

variable "dbt_service_password" {
  description = "Password for the dbt CI service account. Pass via TF_VAR_dbt_service_password."
  type        = string
  sensitive   = true
}

# ── S3 integration ───────────────────────────────────────────

variable "s3_landing_path" {
  description = "S3 URI for the CSV landing zone (e.g. s3://my-bucket/retail/landing/)"
  type        = string
  default     = "s3://retail-pipeline-landing/csv/"
}

variable "s3_iam_role_arn" {
  description = "ARN of the IAM role Snowflake assumes to read from S3"
  type        = string
  default     = ""
}

# ── Feature flags ────────────────────────────────────────────

variable "enable_downstream_task" {
  description = "Create the optional Snowflake task for post-dbt triggers"
  type        = bool
  default     = false
}
