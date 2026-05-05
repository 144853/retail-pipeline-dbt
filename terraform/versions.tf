# ──────────────────────────────────────────────────────────────────────────────
# Provider + Terraform version constraints
# ──────────────────────────────────────────────────────────────────────────────

terraform {
  required_version = ">= 1.8"

  required_providers {
    snowflake = {
      source  = "Snowflake-Labs/snowflake"
      version = "~> 0.95"
    }
  }
}

provider "snowflake" {
  # Credentials via environment variables — never hard-code:
  #   SNOWFLAKE_ACCOUNT   — account identifier
  #   SNOWFLAKE_USER      — username (ACCOUNTADMIN or equivalent for infra)
  #   SNOWFLAKE_PASSWORD   — password
  #   SNOWFLAKE_REGION    — region slug (optional, provider infers from account)
  role = "ACCOUNTADMIN"
}
