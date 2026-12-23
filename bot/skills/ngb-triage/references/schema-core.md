# Core glossary, entity map and conventions

Contents: [Acronyms](#acronyms-and-systems) · [Core data sets](#core-data-sets) · [Query rules](#query-rules-and-conventions) · [Entity map](#entity-relationship-overview) · [Business rules](#ngb-business-rules-and-standard-exclusions) · [Line categories](#invoice-line-category-boundaries) · [Gotchas](#known-data-quality-gotchas)

For column-level detail go to `data-dictionary.md`.

## Acronyms and systems
- **CSA (Customer Service Agreement):** contract document generated from a primary quote and signed by the customer as proof of purchase.
- **BDOM (billing day of month):** anchor day for cycle billing when product rules use BDOM.
- **NGB (NextGen Billing):** current primary billing system (accounts migrated in batches starting May 2026).
- **SF (Salesforce):** primary billing system until mid 2026 before migrating to NGB; manages Lead-to-Order/Contract and post-sales.
- **ST Billing:** ServiceTitan legacy billing system.
- **Snowflake (`DSV_WAREHOUSE` / `SCHEDULE_ENGINE_EXT`):** read-only warehouse. SF replicates every 2 hours; NGB replicates hourly at :30.
- **MRP:** Membership Renewal Protection (`ST_Product_1`, `ST_Product_2`). **PS:** Profitstars (`ST_Product_3` to `ST_Product_10`).
- **OB:** onboarding record (`Onboarding__c` / `VW_SALESFORCE_ONBOARDING_C`).
- **MID / Owner ID:** merchant ID; the same value for Fintech.
- **Escalation boards (Jira):** `L2Q` (Lead-to-Quote/Contract) and `NGB` (Billing-to-Payment).
- Product short forms: `reference-data/product_grouping.csv` (grep it, do not open it whole).

## Core data sets
Prefer the enriched templates in `sql/`: they join the relevant data and apply the standard exclusions.

| Data | Template | Details |
|---|---|---|
| Invoice lines | `sql/invoice-lines-enriched.sql` | Account + Product + Billing Tier + Billing Period across NGB and SF Billing (excludes deleted NGB lines/invoices). |
| Subscriptions | `sql/ngb-subscriptions-enriched.sql` | Account + Product + subscription period with Contract, Account, Product and `SUPPRESSED_USAGE_TENANT` flags. Excludes One-Time. |
| One-time order items | `sql/orderitem-enriched.sql` | Includes Draft orders; excludes system amendments unless manual standalone. |
| Usage (non Call/Chat) | `sql/st-usage-enriched.sql` | Keyed by `TENANT_ID_C`, `PRODUCT_CODE_C`, `USAGE_START_DATE_C`, with `BILL_IMMEDIATELY_C` dedup. |
| SE usage (Live Chat / Voice) | `SCHEDULE_ENGINE_EXT.SE_BILLING.LIVE_CALLS_AND_CHATS_V2` | Keyed by `name_key` (`ONBOARDING_C.CLIENT_KEY_C`). `communication_channel` (Chat, Call, Outbound Call), `is_billable`, `billable_units`, `timestamp_eastern`. Chat = COUNT(*) where billable; voice = SUM(`billable_units`)/2. |
| Cases and churn | `VW_SALESFORCE_CASE` + `DIM_DQ_NGBM_CHURN_CASE_PRODUCT_MAP` | `sql/csa-and-churn-helpers.sql` |
| Opportunities and quotes | `VW_SALESFORCE_OPPORTUNITY`, `VW_SALESFORCE_SBQQ_QUOTE_C`, `VW_SALESFORCE_SBQQ_QUOTE_LINE_C` | Deal stage, Closed Lost renewal checks, primary quotes, sold net prices. |
| Fintech price comparison | `sql/fintech-price-comparison.sql` | ST portal price vs active SF order price. Key: Tenant ID + Product. |
| Fintech duplicate orders | `sql/fintech-duplicate-order.sql` | Same tenant, product and merchant on more than one Activated order. |

## Query rules and conventions
- Read-only: `SELECT` / `WITH` / `SHOW` / `DESCRIBE`.
- Table priority: (1) enriched templates, (2) objects in `data-dictionary.md`, (3) `DSV_WAREHOUSE.PUBLIC` / `DSV_WAREHOUSE.FINANCE`. Say in details mode when you went beyond the templates.
- Everything is a view. Always use fully qualified names.
- Primary key: every Salesforce and NGB object uses `ID` (18-char Salesforce ID or NGB GUID text).
- `TENANT_ID_C` and `TENANT_ID` are text: compare as strings.
- Product group always comes from `DIM_DQ_NGBM_PRODUCT_GROUPING`. Never use `COALESCE(ST_PRODUCT_CODE_C, PRODUCT_SEGMENT_C, PRODUCT_CODE)`.
- Views have no exposed clustering keys. Filter early on dates (`CREATED_AT`, `START_DATE`, `END_DATE`, `INVOICE_DATE`, `USAGE_START_DATE_C`, `SERVICE_DATE`), tenant or account (`TENANT_ID`, `TENANT_ID_C`, `ACCOUNT_ID`), and product (`PRODUCT_CODE_C`, `ST_PRODUCT_CODE`), plus `LIMIT`.
- Big views always need a tenant/account or date filter plus `LIMIT`: Usage Batch Record (11M rows), Tenant Usage (8.9M), Case (3.2M), Order Item (2.6M), SF Invoice Line (2.1M). `NAMEDVALUE` (32M): filter on `NAME`. `FEATURE_GATE_FLAT` (1,780 columns): never `SELECT *`.
- When summarising SQL for a user: Goal, high-level logic, in-line logic per CTE, key conditions, complex calculations.

## Entity relationship overview

```text
ACCOUNT (TENANT_ID_C, CORE_BILLING_SYSTEM_C, NGB_ENABLED_C)
 ├─< CONTRACT (ACCOUNT_ID, ORDER_BDOM_C, ST_MASTER_CONTRACT_C → CONTRACT, WHO_TO_BILL_C, MT flags)
 │    ├─< SBQQ_SUBSCRIPTION_C (SBQQ_CONTRACT_C, SBQQ_PRODUCT_ID_C, SBQQ_ORDER_PRODUCT_C, SBQQ_REVISED_SUBSCRIPTION_C)
 │    └── OPPORTUNITY (SBQQ_RENEWAL_OPPORTUNITY_C)  ← renewal / Closed Lost checks
 ├─< ORDER (ACCOUNT_ID, OPPORTUNITY_ID, MASTER_ORDER_C) ──< ORDER_ITEM (ORDER_ID, PRODUCT_2_ID, ORIGINAL_ORDER_ITEM_ID)
 ├─< OPPORTUNITY ── SBQQ_QUOTE_C (primary) ──< SBQQ_QUOTE_LINE_C
 ├─< CASE (churn) · ONBOARDING_C · RATE_ADJUSTMENT_C · OPPORTUNITY_CHILD_ASSOCIATION_C (MT children)
 │
 ├─ NGB (current)
 │    FACT_NGB_INVOICES ──< FACT_NGB_INVOICE_LINE_ITEMS
 │      │  ├→ SBQQ_SUBSCRIPTION_C (SUBSCRIPTION_ID) → CONTRACT → ACCOUNT
 │      │  ├→ PRODUCT_2 (PRODUCT_ID) → Xref_Product_Group (PRODUCT_CODE)
 │      │  └→ ORDER_ITEM / ORDER (ORDER_ITEM_ID / ORDER_ID) [manual and one-time lines]
 │      ├── FACT_NGB_INVOICE_METADATA (1:1, STATUS)
 │      ├── FACT_NGB_INVOICE_TAX_DETAILS / FACT_NGB_INVOICE_LINE_ITEM_TAX_SUMMARY (latest row)
 │      └── FACT_NGB_DELETED_INVOICES / FACT_NGB_DELETED_INVOICE_LINE_ITEMS (exclude)
 │    Payments: PAYMENT_RECORDS ──< PAYMENT_INVOICE_METADATA (→ invoice)
 │              PAYMENT_TRANSACTIONS ──< REFERENCE_ALLOCATIONS (→ invoice / pre-payment) ──< PAYMENT_REFUNDS
 │
 ├─ Usage: USAGE_BATCH_RECORD_C (TENANT_ID_C + PRODUCT_CODE_C + USAGE_START_DATE_C)
 │         → AMENDMENT_BATCH_C → TENANT_USAGE_C → TENANT_SUMMARY_C
 │
 └─ SF Billing (legacy): BLNG_INVOICE_C ──< BLNG_INVOICE_LINE_C (→ ORDER_ITEM) · credit notes

DATA_GOVERNANCE reference: PRODUCT_GROUPING · SUPERSEEDED_PRODUCTS · CHURN_CASE_PRODUCT_MAP · UNSUPPORTED_PRODUCTS
TENANT_DATA: FEATURE_GATE_FLAT · NAMEDVALUE (keyed by _TENANT_ID = ACCOUNT.TENANT_ID_C)
```

## NGB business rules and standard exclusions

| Term | Definition |
|---|---|
| Tenant | `COALESCE(NULLIF(TRIM(a.TENANT_ID_C),''), a.ID)` |
| Product group | `COALESCE(xpg.PRODUCT_GROUP, p.PRODUCT_CODE)` via `DIM_DQ_NGBM_PRODUCT_GROUPING` on `PRODUCT_CODE` |
| BDOM | `CONTRACT.ORDER_BDOM_C`; BDOM date = `DATEADD(day, TO_NUMBER(TRIM(BDOM))-1, month_start)` capped at month end |
| Billing type | `COALESCE(NULLIF(TRIM(p.SBQQ_BILLING_TYPE_C),''),'Arrears')`. Arrears: line `END_DATE = run date - 1`. Advance: line `START_DATE = run date` |
| Billing frequency | Monthly every month; Quarterly / Semiannual / Annual when `MOD(DATEDIFF(month, SUB_START, run_date), 3/6/12) = 0` |
| NGB tenant | `a.CORE_BILLING_SYSTEM_C = 'NextGen Billing' AND COALESCE(a.NGB_ENABLED_C,'2026-01-01') <= run_date` |
| Line category (normalised) | '0','1' → Regular; '2' → Overage; '3' → Regular if the start date is on the original order's BDOM or service date, else Manual; '4' → Shortfall |
| Billable sub (multi-tenant) | `(IS_CHILD_CONTRACT_C AND MULTI_TENANT_DEAL_C) OR NOT COALESCE(MULTI_TENANT_DEAL_C,FALSE)`. GMV exception: for Core_Roofing / Core_Construction on an MT deal, the opposite applies (billable unless child) |
| Charge-type override | `ST_Legacy_13` with `BILLING_QTY_C='Tenant'`, and `ST_FO0001` / `ST_AP0001` → 'Recurring - Usage + Min' |
| Pricing model | Slab when `NBRLY_GROUP_C` is set or the code is FO0001/AP0001 (tier from `il.RANGE`); Block when `ST_Legacy_11`; otherwise Other |

Standard exclusions (expected billing):
- Master contracts and orders: `IS_MASTER_ORDER_C = FALSE`, except where who-to-bill-GMV = Parent.
- Test accounts: `account.TEST_ACCOUNT_C = FALSE`, `invoice.IS_TEST = FALSE`.
- Account hold: exclude `NG_HOLD_ACCOUNT_STATUS_C IN ('Billing Hold','Payment Hold For Payment Plan')`. NULL counts as None.
- Revised subscription: for usage-based products, skip a subscription that has a revision (`rev.SBQQ_REVISED_SUBSCRIPTION_C = s.ID`) starting after the run date.
- Deleted invoices: a matching deleted line means billed then removed, not missed. Flag it separately.
- `Hold_Billing__c`: `true` maps to InvoiceEnable and `false` to PaymentEnable (do not treat `true` as stop all invoices). `Suppress_Billing__c = true` suppresses usage billing.

## Invoice line category boundaries
- `ADVANCED (Category 0)`: advance-billed commitment quantity (`rules-usage-min-advance.md`, `rules-marketing-pro-advance.md`).
- `ARREARS (Category 1)`: arrears usage and consumption. `Recurring - Usage` is in `rules-recurring-onetime.md`; **general Category 1 reconciliation rules are out of pack**.
- `OVERAGE (Category 2)`: incremental seats above the advance baseline.
- `MANUAL (Category 3)`: standalone manual order lines.
- `SHORTFALL (Category 4)`: parent minimum-commitment shortfall (`rules-multitenant-shortfall.md`).
- `CREDIT_ISSUANCE (Category 5)`: prepaid credit issuance or drawdown, for example Virtual Agent / Voice Agent Credit Commits. **Billing rules are not in the pack: escalate if disputed.**

## Known data-quality gotchas
- `ORDER_BDOM_C` and `BLNG_BILLING_DAY_OF_MONTH_C` are text. Use `TRY_TO_NUMBER(TRIM(...))`.
- NGB line dates are `TIMESTAMP_NTZ`; SF line dates are `DATE`; SF `CREATED_DATE` is `TIMESTAMP_TZ`. Cast before any UNION. Timestamps are shown in PT.
- NGB payment `STATUS` codes (0 to 6) are undocumented (UNCONFIRMED). Ask the user before interpreting them.
- Source spelling: `SUPERCEDING_PRODUCT_CODE` and the table `DIM_DQ_NGBM_SUPERSEEDED_PRODUCTS` are misspelled in the source (that is correct, do not "fix" them).
- `DIM_DQ_NGBM_UNSUPPORTED_PRODUCTS` lists product codes NGB does not support (UNCONFIRMED; not yet referenced in the NGB queries). Verify with the user before relying on it.
