{#
    Macro: generate_schema_name
    Purpose:
        Overrides dbt's default schema name generation to route models
        into medallion-architecture schemas based on the model's folder
        and the current environment.

        Behavior:
        - dev environment:  <target_schema>_<custom_schema>  (e.g., dev_bronze)
        - prod environment: <custom_schema> as-is             (e.g., bronze)

        This prevents dev runs from writing into production schemas while
        keeping prod schema names clean.
    Arguments:
        - custom_schema_name: the +schema config value (bronze/silver/gold)
        - node: the dbt node object (model, seed, snapshot)
    Usage:
        Automatically called by dbt. No manual invocation needed.
#}

{% macro generate_schema_name(custom_schema_name, node) -%}

    {%- set default_schema = target.schema -%}
    {%- set environment = var('environment', 'dev') -%}

    {%- if custom_schema_name is none -%}
        -- No custom schema configured — fall back to the target schema
        {{ default_schema }}

    {%- elif environment == 'prod' -%}
        -- Production: use the custom schema directly (bronze, silver, gold)
        -- so BI tools connect to clean, predictable schema names
        {{ custom_schema_name | trim }}

    {%- else -%}
        -- Non-production: prefix with target schema to isolate dev/staging
        -- e.g., dev_bronze, staging_silver
        {{ default_schema }}_{{ custom_schema_name | trim }}

    {%- endif -%}

{%- endmacro %}
