{#
    Macro: audit_columns
    Purpose:
        Adds standard audit columns to every bronze model:
        - ingestion_ts: when the row was processed into bronze
        - source_file: MD5 hash of the source metadata file name for lineage
    Usage:
        {{ audit_columns() }}
    These columns enable downstream debugging — you can trace any row
    back to the exact Snowpipe file and ingestion time.
#}

{% macro audit_columns() %}
    -- Timestamp of when this bronze model processed the row
    current_timestamp()     as ingestion_ts,
    -- Hash of the source file metadata for lineage tracking.
    -- metadata$filename is a Snowflake-specific pseudo-column set by Snowpipe.
    -- Falls back to 'manual_load' when data is loaded outside Snowpipe.
    md5(coalesce(metadata$filename, 'manual_load')) as source_file
{% endmacro %}
