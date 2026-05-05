# ──────────────────────────────────────────────────────────────────────────────
# Backend configuration
# ──────────────────────────────────────────────────────────────────────────────
# Local backend is fine for single-developer / interview-demo use.
# Switch to S3 when you have a team or CI that needs shared state.

terraform {
  backend "local" {
    path = "terraform.tfstate"
  }

  # ── Uncomment for shared remote state ──────────────────────
  # backend "s3" {
  #   bucket         = "retail-pipeline-terraform-state"
  #   key            = "retail-pipeline-dbt/terraform.tfstate"
  #   region         = "us-east-1"
  #   encrypt        = true
  #   dynamodb_table = "terraform-lock"
  # }
}
