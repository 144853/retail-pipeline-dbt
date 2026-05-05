{#
    Macro: currency_to_usd
    Purpose:
        Converts a monetary amount from its source currency to USD
        using the fx_rates seed table. Currently supports CAD -> USD.
    Arguments:
        - amount_column: the column containing the monetary value
        - currency_column: the column containing the ISO 4217 code
    Usage:
        {{ currency_to_usd('unit_price', 'currency') }}
    Returns:
        A SQL expression that multiplies the amount by the appropriate
        exchange rate. USD amounts pass through unchanged (rate = 1.0).
#}

{% macro currency_to_usd(amount_column, currency_column) %}
    -- Multiply the amount by the FX rate to normalize to USD.
    -- The fx_rates seed has one row per currency with rate_to_usd.
    -- If a currency is missing from the seed, the coalesce defaults to 1.0
    -- to avoid silent NULLs — but the accepted_values test on currency
    -- should catch unsupported currencies before they reach here.
    (
        {{ amount_column }} * coalesce(
            (
                select fx.rate_to_usd
                from {{ ref('fx_rates') }} fx
                where fx.currency_code = {{ currency_column }}
            ),
            1.0  -- fallback: assume USD if currency not found
        )
    )::decimal(18,2)
{% endmacro %}
