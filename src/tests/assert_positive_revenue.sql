{#
    Test: assert_positive_revenue
    Purpose:
        Singular test that verifies no rows in gld_daily_sales_by_region
        have zero or negative total revenue. A failing row indicates
        either a data quality issue upstream (e.g., negative prices)
        or a bug in currency conversion.
    Convention:
        dbt singular tests return rows that FAIL the assertion.
        An empty result set means the test passes.
#}

-- Any row returned here represents a date/region with non-positive revenue,
-- which should never happen in a correctly functioning pipeline.
select
    report_date,
    region,
    total_revenue_usd
from {{ ref('gld_daily_sales_by_region') }}
where total_revenue_usd <= 0
