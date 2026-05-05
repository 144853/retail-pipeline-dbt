.PHONY: setup test run-local deploy destroy clean lint docs

VENV := .venv
PIP := $(VENV)/bin/pip
DBT := $(VENV)/bin/dbt
PYTHON := $(VENV)/bin/python

# ──────────────────────────────────────────────────────────────
# Setup
# ──────────────────────────────────────────────────────────────

setup: $(VENV)/bin/activate
	$(PIP) install --upgrade pip
	$(PIP) install dbt-snowflake==1.8.3 sqlfluff sqlfluff-templater-dbt ruff pytest
	cd src && $(DBT) deps
	@echo "\n✓ Setup complete. Activate with: source $(VENV)/bin/activate"

$(VENV)/bin/activate:
	python3 -m venv $(VENV)

# ──────────────────────────────────────────────────────────────
# Lint
# ──────────────────────────────────────────────────────────────

lint:
	cd src && sqlfluff lint models/ --dialect snowflake --templater dbt --ignore parsing
	ruff check .

lint-fix:
	cd src && sqlfluff fix models/ --dialect snowflake --templater dbt --ignore parsing
	ruff check --fix .

# ──────────────────────────────────────────────────────────────
# dbt commands
# ──────────────────────────────────────────────────────────────

test:
	cd src && $(DBT) test

run-local:
	cd src && $(DBT) snapshot && $(DBT) run && $(DBT) test

run-full-refresh:
	cd src && $(DBT) snapshot && $(DBT) run --full-refresh && $(DBT) test

compile:
	cd src && $(DBT) parse && $(DBT) compile

docs:
	cd src && $(DBT) docs generate && $(DBT) docs serve --port 8080

# ──────────────────────────────────────────────────────────────
# Deploy (Terraform + dbt)
# ──────────────────────────────────────────────────────────────

deploy:
	cd terraform && terraform init && terraform apply -auto-approve
	cd src && $(DBT) deps && $(DBT) seed && $(DBT) snapshot && $(DBT) run && $(DBT) test
	@echo "\n✓ Deploy complete."

# ──────────────────────────────────────────────────────────────
# Destroy
# ──────────────────────────────────────────────────────────────

destroy:
	cd terraform && terraform destroy
	@echo "\n✓ Infrastructure destroyed."

# ──────────────────────────────────────────────────────────────
# Clean
# ──────────────────────────────────────────────────────────────

clean:
	rm -rf $(VENV)
	rm -rf src/target src/dbt_packages src/logs
	rm -rf terraform/.terraform terraform/.terraform.lock.hcl
	find . -type d -name __pycache__ -exec rm -rf {} + 2>/dev/null || true
	@echo "\n✓ Clean complete."
