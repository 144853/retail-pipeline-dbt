# Data Model

Complete schema reference for every table in the pipeline, organized by medallion layer.

---

## Bronze layer

Bronze models are 1:1 mirrors of the source data. No business logic is applied. Two metadata columns are appended to every bronze table.

### bronze.raw_customers

Source: `data/sample/customers.csv` via external stage or seed.

| Column | Type | Description |
|---|---|---|
| customer_id | VARCHAR | Source customer identifier (e.g., CUST001). Natural key. |
| first_name | VARCHAR | Customer first name, as-is from source. |
| last_name | VARCHAR | Customer last name, as-is from source. |
| email | VARCHAR | Email address. Not validated at this layer. |
| address | VARCHAR | Street address. May contain updates (SCD source). |
| city | VARCHAR | City name. |
| state | VARCHAR | US state abbreviation (2 chars). |
| zip_code | VARCHAR | Stored as string to preserve leading zeros. |
| country | VARCHAR | ISO 2-letter country code. |
| registration_date | VARCHAR | Date string in source format (YYYY-MM-DD). Not cast yet. |
| _loaded_at | TIMESTAMP_NTZ | When this row was ingested by dbt. |
| _source_file | VARCHAR | Filename or stage path the row originated from. |

**Deduplication:** `row_number() over (partition by customer_id order by _loaded_at desc) = 1`. Source data contains duplicate customer_id rows (e.g., CUST002 appears twice with different addresses).

### bronze.raw_products

Source: `data/sample/products.csv`

| Column | Type | Description |
|---|---|---|
| product_id | VARCHAR | Source product identifier (e.g., PROD001). Natural key. |
| product_name | VARCHAR | Display name. |
| category | VARCHAR | Top-level category. Known issue: inconsistent naming (e.g., "Electronics" vs "Tech"). |
| subcategory | VARCHAR | Sub-category within the parent. |
| unit_price | NUMBER(10,2) | List price in the stated currency. |
| currency | VARCHAR | ISO currency code (USD, CAD). |
| supplier | VARCHAR | Supplier company name. |
| weight_kg | NUMBER(6,2) | Product weight in kilograms. |
| _loaded_at | TIMESTAMP_NTZ | Ingestion timestamp. |
| _source_file | VARCHAR | Source file path. |

**Deduplication:** Same pattern as customers. PROD001 and PROD003 have duplicate rows with inconsistent category values.

### bronze.raw_sales_transactions

Source: `data/sample/sales_transactions.csv`

| Column | Type | Description |
|---|---|---|
| transaction_id | VARCHAR | Source transaction identifier (e.g., TXN001). |
| customer_id | VARCHAR | Foreign key to customers. |
| product_id | VARCHAR | Foreign key to products. |
| quantity | NUMBER | Units purchased. |
| unit_price | NUMBER(10,2) | Price at time of sale. May be NULL (known issue: TXN005, TXN018). |
| currency | VARCHAR | Transaction currency (USD, CAD). |
| transaction_date | VARCHAR | Date string in mixed formats (see silver layer). |
| store_id | VARCHAR | Store location identifier. |
| region | VARCHAR | Geographic region (Northeast, Southeast, West, Midwest). |
| _loaded_at | TIMESTAMP_NTZ | Ingestion timestamp. |
| _source_file | VARCHAR | Source file path. |

**Deduplication:** TXN001 appears twice (exact duplicate). Removed via `row_number()`.

---

## Silver layer

Silver models apply type casting, normalization, null handling, and referential integrity checks. These are the "trusted" tables that downstream models should reference.

### silver.stg_customers

| Column | Type | Description |
|---|---|---|
| customer_id | VARCHAR(10) | Primary key. Unique, not null enforced. |
| first_name | VARCHAR(100) | Trimmed. |
| last_name | VARCHAR(100) | Trimmed. |
| full_name | VARCHAR(201) | Computed: `first_name \|\| ' ' \|\| last_name`. |
| email | VARCHAR(255) | Lowercased, trimmed. |
| address | VARCHAR(500) | Current address (latest record from bronze dedup). |
| city | VARCHAR(100) | Trimmed. |
| state | VARCHAR(2) | Uppercased. |
| zip_code | VARCHAR(10) | Preserved as string. |
| country | VARCHAR(2) | Uppercased. |
| registration_date | DATE | Cast from VARCHAR. Format: YYYY-MM-DD. |
| _loaded_at | TIMESTAMP_NTZ | Inherited from bronze. |

**Tests:** unique + not_null on `customer_id`, not_null on `email`, `accepted_values` on `country` (US).

### silver.stg_products

| Column | Type | Description |
|---|---|---|
| product_id | VARCHAR(10) | Primary key. |
| product_name | VARCHAR(255) | Trimmed. |
| category | VARCHAR(100) | Standardized: "Tech" mapped to "Electronics". |
| subcategory | VARCHAR(100) | Trimmed. |
| unit_price_usd | NUMBER(10,2) | Converted to USD. CAD prices multiplied by a configurable exchange rate (default 0.75). |
| original_currency | VARCHAR(3) | The currency before conversion, preserved for audit. |
| supplier | VARCHAR(255) | Trimmed. |
| weight_kg | NUMBER(6,2) | Unchanged. |
| _loaded_at | TIMESTAMP_NTZ | Inherited from bronze. |

**Tests:** unique + not_null on `product_id`, `expect_column_values_to_be_between` on `unit_price_usd` (0, 10000).

### silver.stg_sales_transactions

| Column | Type | Description |
|---|---|---|
| transaction_id | VARCHAR(10) | Primary key. |
| customer_id | VARCHAR(10) | FK to stg_customers. |
| product_id | VARCHAR(10) | FK to stg_products. |
| quantity | INTEGER | Cast from NUMBER. |
| unit_price_usd | NUMBER(10,2) | Converted to USD. NULLs coalesced with product list price from stg_products. |
| line_total_usd | NUMBER(12,2) | Computed: `quantity * unit_price_usd`. |
| original_currency | VARCHAR(3) | Pre-conversion currency. |
| transaction_date | DATE | Normalized from mixed formats (YYYY-MM-DD, MM/DD/YYYY, YYYY/MM/DD, DD-MM-YYYY). |
| store_id | VARCHAR(10) | Store identifier. |
| region | VARCHAR(50) | Geographic region. |
| _loaded_at | TIMESTAMP_NTZ | Inherited from bronze. |

**Date normalization logic:** The source data contains at least four date formats. The silver model uses a `try_to_date` chain:

```sql
coalesce(
    try_to_date(transaction_date, 'YYYY-MM-DD'),
    try_to_date(transaction_date, 'MM/DD/YYYY'),
    try_to_date(transaction_date, 'YYYY/MM/DD'),
    try_to_date(transaction_date, 'DD-MM-YYYY')
)
```

**Tests:** unique + not_null on `transaction_id`, relationships to `stg_customers` and `stg_products`, not_null on `transaction_date`, warn-severity not_null on `unit_price_usd`.

---

## Gold layer

Gold models implement business logic and are designed for direct BI consumption. They follow a star schema pattern with dimension and fact tables.

### gold.dim_customers

| Column | Type | Description |
|---|---|---|
| customer_key | VARCHAR | Surrogate key via `dbt_utils.generate_surrogate_key`. |
| customer_id | VARCHAR(10) | Natural key (degenerate dimension). |
| full_name | VARCHAR(201) | From stg_customers. |
| email | VARCHAR(255) | Current email. |
| city | VARCHAR(100) | Current city. |
| state | VARCHAR(2) | Current state. |
| country | VARCHAR(2) | Current country. |
| registration_date | DATE | When the customer first registered. |
| days_since_registration | INTEGER | `datediff('day', registration_date, current_date())`. |
| customer_segment | VARCHAR(20) | Derived: 'New' (< 180 days), 'Established' (180-365), 'Loyal' (> 365). |
| _loaded_at | TIMESTAMP_NTZ | Latest load timestamp. |

### gold.dim_products

| Column | Type | Description |
|---|---|---|
| product_key | VARCHAR | Surrogate key. |
| product_id | VARCHAR(10) | Natural key. |
| product_name | VARCHAR(255) | Display name. |
| category | VARCHAR(100) | Standardized category. |
| subcategory | VARCHAR(100) | Subcategory. |
| unit_price_usd | NUMBER(10,2) | Current list price in USD. |
| supplier | VARCHAR(255) | Supplier name. |
| weight_kg | NUMBER(6,2) | Product weight. |
| price_tier | VARCHAR(20) | Derived: 'Budget' (< $25), 'Mid-Range' ($25-$100), 'Premium' (> $100). |
| _loaded_at | TIMESTAMP_NTZ | Latest load timestamp. |

### gold.fct_sales

Grain: one row per unique transaction line item.

| Column | Type | Description |
|---|---|---|
| sale_key | VARCHAR | Surrogate key. |
| transaction_id | VARCHAR(10) | Degenerate dimension. |
| customer_key | VARCHAR | FK to dim_customers. |
| product_key | VARCHAR | FK to dim_products. |
| transaction_date | DATE | Sale date. |
| quantity | INTEGER | Units sold. |
| unit_price_usd | NUMBER(10,2) | Sale price in USD. |
| line_total_usd | NUMBER(12,2) | Revenue for this line. |
| store_id | VARCHAR(10) | Store location. |
| region | VARCHAR(50) | Geographic region. |

### gold.agg_daily_sales

Pre-aggregated daily sales summary for dashboard performance.

| Column | Type | Description |
|---|---|---|
| sale_date | DATE | Calendar date. |
| region | VARCHAR(50) | Geographic region. |
| total_transactions | INTEGER | Count of distinct transaction_ids. |
| total_quantity | INTEGER | Sum of units sold. |
| total_revenue_usd | NUMBER(14,2) | Sum of line_total_usd. |
| avg_order_value_usd | NUMBER(10,2) | total_revenue_usd / total_transactions. |

### gold.agg_customer_lifetime_value

| Column | Type | Description |
|---|---|---|
| customer_key | VARCHAR | FK to dim_customers. |
| customer_id | VARCHAR(10) | Natural key for readability. |
| full_name | VARCHAR(201) | Customer name. |
| first_purchase_date | DATE | Earliest transaction_date. |
| last_purchase_date | DATE | Most recent transaction_date. |
| total_orders | INTEGER | Count of distinct transactions. |
| total_items | INTEGER | Sum of quantity across all orders. |
| lifetime_revenue_usd | NUMBER(14,2) | Sum of all line_total_usd. |
| avg_order_value_usd | NUMBER(10,2) | lifetime_revenue_usd / total_orders. |
| days_between_first_last | INTEGER | Span of customer activity. |
| customer_segment | VARCHAR(20) | Inherited from dim_customers. |

---

## Snapshots

### snapshots.snp_customers

SCD Type 2 history for customer dimension attributes.

| Column | Type | Description |
|---|---|---|
| customer_id | VARCHAR | Natural key. |
| *(all columns from bronze.raw_customers)* | | |
| dbt_scd_id | VARCHAR | Hash of the record version. |
| dbt_updated_at | TIMESTAMP_NTZ | When this version was detected. |
| dbt_valid_from | TIMESTAMP_NTZ | Start of validity window. |
| dbt_valid_to | TIMESTAMP_NTZ | End of validity window. NULL = current record. |
