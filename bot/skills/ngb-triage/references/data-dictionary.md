# Snowflake data dictionary

Contents: [1 Reference tables](#1-reference-tables--dsv_warehousedata_governance) · [2 NGB](#2-ngb-current--dsv_warehousefinance) · [3 Salesforce CPQ/CRM](#3-salesforce-cpq--crm--dsv_warehousepublic) · [4 Legacy SF Billing](#4-sf-billing-legacy--dsv_warehousefinance) · [5 Fintech sources](#5-fintech-sources)

Everything is a view; use fully qualified names. Row counts are approximate. On any conflict between this file and retrieved data, flag it as UNCONFIRMED; do not guess.

## 1. Reference tables (`DSV_WAREHOUSE.DATA_GOVERNANCE`)

**DIM_DQ_NGBM_PRODUCT_GROUPING ("Xref_Product_Group", 421 rows, 93 groups).** Official mapping of product code to product group; the main matching key with tenant. Columns: `PRODUCT_ID`, `PRODUCT_CODE`, `PRODUCT_GROUP`, `PRODUCT_NAME`, `EXTRACT_DATE`. Join on `PRODUCT_CODE`, not `PRODUCT_ID`:
```sql
LEFT JOIN DSV_WAREHOUSE.DATA_GOVERNANCE.DIM_DQ_NGBM_PRODUCT_GROUPING xpg ON xpg.PRODUCT_CODE = p.PRODUCT_CODE
-- PRODUCT_GROUP = COALESCE(xpg.PRODUCT_GROUP, p.PRODUCT_CODE)   (unmapped -> raw product code)
```
Examples: `MP0001` → `ST_Product_11` (Marketing Pro, 134 codes in the group); `AP0001`, `FO0001` → `Max` (bundles); `1410` → `ST_Legacy_0`; `411` → `ST_Legacy_13`; `SE0072` → `Live Chat`; `SE0073` → `Live Voice`; `CT0001-3`, `RF00xx` → `GMV`.

**DIM_DQ_NGBM_SUPERSEEDED_PRODUCTS (12 rows).** Bundle supersede map. If a tenant has an active "Max" bundle subscription (`AP0001`/`FO0001`), the product groups it replaces are not expected to bill separately, even for a $0 bundle. Columns: `SUPERCEDING_PRODUCT_CODE` (one S), `PRODUCT_GROUP`.

**DIM_DQ_NGBM_CHURN_CASE_PRODUCT_MAP (22 rows).** Maps `CASE.PRODUCT_TYPE_C` to a product category or segment (one case type can map to several). Columns: `CHURN_PRODUCT_TYPE`, `MAPPED_PRODUCT_TYPE`. Unmapped types become 'Other'.

**DIM_DQ_NGBM_UNSUPPORTED_PRODUCTS (46 rows).** Columns: `PRODUCT_CODE`, `EXTRACT_DATE`. Product codes NGB does not support (UNCONFIRMED; verify before relying on it).

## 2. NGB (current): `DSV_WAREHOUSE.FINANCE`

**FACT_NGB_INVOICES (~104K).** One row per invoice header. Identity: `INVOICE_NAME`, `CONSOLIDATED_INVOICE_NAME`, `SOURCE`, `CATEGORY` (only REGULAR today). Parties: `TENANT_ID`, `ACCOUNT_ID` (bill-to), `PARENT_ACC_ID`, `MERCHANT_ID`. Dates and amount: `INVOICE_DATE`, `CHARGE_DATE`, `INVOICE_DUE_DATE`, `SUB_TOTAL_AMOUNT`. Multi-tenant flags: `IS_MASTER_INVOICE`, `IS_MULTI_TENANT`, `IS_CONSOLIDATION`, `WHO_TO_BILL`, `WHO_TO_BILL_NRR`. Other: `HOLD_TYPE`, `IS_TEST`, `NOTES`, `CREATED_AT`, `CREATED_BY`. Joins: `inv.ID = il.INVOICE_ID`; `im.INVOICE_ID = inv.ID`. Filter: `COALESCE(inv.IS_TEST, FALSE) = FALSE`.

**FACT_NGB_INVOICE_LINE_ITEMS (~421K).** One row per invoice line (product x billing period).
- Links: `INVOICE_ID`, `SUB_INVOICE_ID`, `SUBSCRIPTION_ID`, `CONTRACT_ID`, `ORDER_ID`, `ORDER_ITEM_ID`, `MASTER_ORDER_ID`, `MASTER_ORDER_ITEM_ID`, `WD_REF_ORDER_ID` / `WD_REF_ORDER_ITEM_ID` (Workday), `REFERENCE_ID`.
- Parties: `TENANT_ID`, `ACCOUNT_ID`, `BILL_TO_ACCOUNT_ID`, `MERCHANT_ID`.
- Product: `PRODUCT_ID` (→ PRODUCT_2), `PRODUCT_NAME`, `SF_PRODUCT_NAME`, `ST_PRODUCT_CODE`, `ST_CHARGE_TYPE` ('5' = usage).
- Period: `START_DATE`, `END_DATE`, `BILLING_PERIOD_START_DATE`, `BILLING_PERIOD_END_DATE`, `BILLING_DAY_OF_MONTH`, `DAYS_USED`.
- Quantity and price: `QUANTITY`, `USAGE_QUANTITY`, `PRORATED_QUANTITY`, `UNIT_PRICE` (prorated), `PRORATED_UNIT_PRICE`, `PRORATION_FACTOR`, `MIN_COMMITMENT`, `RANGE` (slab tier), `SUB_TOTAL_AMOUNT`.
- `CATEGORY`: '0' Advance, '1' Arrears, '2' Overage / incremental usage, '3' Manual, '4' Shortfall.
- Other: `IS_FREE_QUANTITY`, `SUPPRESS_USAGE`, `USAGE_ID`, `NOTES`, `CREATED_AT`.
- Joins: `s.ID = il.SUBSCRIPTION_ID` (LEFT JOIN: manual and one-time lines have no subscription; use `COALESCE(il.SUBSCRIPTION_ID, ooi.SBQQ_SUBSCRIPTION_C)` through the order item). `p.ID = il.PRODUCT_ID`. `oi.ID = il.ORDER_ITEM_ID`, then `ooi.ID = oi.ORIGINAL_ORDER_ITEM_ID` and `oo.ID = ooi.ORDER_ID`.
- Monthly (BDOM) billing: `CATEGORY IN ('0','1','3')`. Category 2 follows a different process.

**FACT_NGB_INVOICE_METADATA (~106K).** One row per invoice; unique on `INVOICE_ID`. Fields: `STATUS`, `STATE`, `HOLD_TYPE`, `SUB_TOTAL_AMOUNT`, `CC_SURCHARGE_AMOUNT`, `IS_DELETED`. `STATUS` values: DRAFT, C_DRAFT, HOLD-POSTING, POSTED, PROCESSING, HOLD-PAYMENT, PAID, PARTIALLY_PAID, FAILED, CREDIT_FAILURE, EXEMPTED, REFUNDED, CANCELLED.

| Use case | Status filter |
|---|---|
| Billed (default) | `STATUS NOT IN ('CANCELLED')` |
| Duplicate billing | also exclude 'REFUNDED' |
| Delayed billing (finalised only) | `NOT IN ('CANCELLED','DRAFT','C_DRAFT','HOLD-POSTING')` |

**FACT_NGB_DELETED_INVOICES / FACT_NGB_DELETED_INVOICE_LINE_ITEMS.** Invoices and lines created and later deleted (correction, rebilling). Line columns used: `ID`, `TENANT_ID`, `ST_PRODUCT_CODE`, `START_DATE`, `END_DATE`. Exclude a line when its own ID is in the deleted lines, or its `INVOICE_ID` is in the deleted invoices (see the `NGB_Deleted_Lines` CTE in `sql/invoice-lines-enriched.sql`). A deleted line for the same tenant + group + expected date is not a missed bill: flag it separately.

**FACT_NGB_INVOICE_TAX_DETAILS / FACT_NGB_INVOICE_LINE_ITEM_TAX_SUMMARY.** Invoice level: `INVOICE_ID`, `TOTAL_TAX_AMOUNT`, `TOTAL_AMOUNT`. Line level: `LINE_ID`, `TAX_AMOUNT`. Both have multiple versions: take the latest with `QUALIFY ROW_NUMBER() OVER (PARTITION BY INVOICE_ID|LINE_ID ORDER BY MODIFIED_AT DESC) = 1`. Totals: line = `SUB_TOTAL_AMOUNT + COALESCE(lt.TAX_AMOUNT,0)`; invoice = `COALESCE(it.TOTAL_AMOUNT, inv.SUB_TOTAL_AMOUNT)`.

**Payments.** Numeric payment `STATUS` codes (0 to 6) are UNCONFIRMED: ask the user before interpreting them.
- `FACT_NGB_PAYMENT_RECORDS` (~98K): one row per payment record. `PAYMENT_ID`, `ACCOUNT_ID`, `TENANT_ID`, `TRANSACTION_NAME`; amounts `AMOUNT`, `TOTAL_AMOUNT`, `STRIPE_FEE`, `CREDIT_CARD_SERVICE_FEE_TOTAL_AMOUNT`; method `PAYMENT_TYPE`, `PAYMENT_MODE`, `PAYMENT_GATEWAY`, `SERVICE_TYPE`; status `STATUS` (codes 2 to 6, unconfirmed), `PAYMENT_COMPLETION_DATE`, `ATTEMPT_NUMBER`, `TOTAL_FAILURES`, `FAILURE_CODE`, `LAST_FAILURE_MESSAGE`, `STRIPE_CHARGE_ID`. Join: `pim.PAYMENT_ID = pr.PAYMENT_ID`.
- `FACT_NGB_PAYMENT_INVOICE_METADATA` (~98K): one row per payment x invoice (bridge). `PAYMENT_ID`, `INVOICE_ID`, `ACCOUNT_ID`, `TENANT_ID`, `AMOUNT`, `TOTAL_AMOUNT`, `STATUS` (0 to 6, unconfirmed), `APPLIED_CREDITS`, `FAILURE_CODE`.
- `FACT_NGB_PAYMENT_TRANSACTIONS` (~93K): one row per processor (Stripe) transaction. `PAYMENT_ID`, `PAYMENT_INTENT_ID`, `CUSTOMER_ID`, `AMOUNT`, `CURRENCY`, `PAYMENT_PROCESSOR`, `PAYMENT_TYPE`, `SERVICE_TYPE`, `STATUS` (Completed | Processing | Failed), `STRIPE_CHARGE_ID`. Join: `ra.TRANSACTION_ID = pt.ID`.
- `FACT_NGB_REFERENCE_ALLOCATIONS` (~91K): one row per allocation of a transaction to a reference. `TRANSACTION_ID`, `REFERENCE_TYPE` (INVOICE | PRE-PAYMENT), `REFERENCE_ID`, `ALLOCATED_AMOUNT`, `AMOUNT_REFUNDABLE`.
- `FACT_NGB_PAYMENT_REFUNDS` (~231): one row per refund attempt. `REFUND_ID`, `REFERENCE_TYPE`, `REFERENCE_ID`, `ALLOCATION_ID`, `AMOUNT`, `STATUS` (Completed | Processing | Failed), `FAILURE_CODE`.

## 3. Salesforce CPQ / CRM: `DSV_WAREHOUSE.PUBLIC`

**VW_SALESFORCE_ACCOUNT (~1.28M).** Identity: `TENANT_ID_C`, `TENANT_NAME_C`, `NAME`. Billing system: `CORE_BILLING_SYSTEM_C` (`NextGen Billing` | `Salesforce Billing`; blank = SF Billing), `NGB_ENABLED_C` (date the tenant moved to NGB). Status: `NG_HOLD_ACCOUNT_STATUS_C`, `CUSTOMER_STATUS_PICKLIST_C`, `TEST_ACCOUNT_C`, `IS_DELETED`. Tenant key: `COALESCE(NULLIF(TRIM(a.TENANT_ID_C),''), a.ID)`. Account resolution for NGB lines: default `a.ID = COALESCE(c.ACCOUNT_ID, inv.ACCOUNT_ID)` (contract account first, then invoice account); bill-to = `inv.ACCOUNT_ID`. Billing account for multi-tenant deals: `IFF(c.WHO_TO_BILL_C='Parent' AND c.ST_MASTER_CONTRACT_C IS NOT NULL, mc.ACCOUNT_ID, c.ACCOUNT_ID)`.

**VW_SALESFORCE_SBQQ_SUBSCRIPTION_C (~683K): drives expected NGB billing.** One row per subscription segment.
- Links: `SBQQ_CONTRACT_C`, `SBQQ_PRODUCT_ID_C` (→ PRODUCT_2), `SBQQ_ORDER_PRODUCT_C` (→ ORDER_ITEM), `SBQQ_REVISED_SUBSCRIPTION_C`.
- Dates: `SBQQ_START_DATE_C`, `SBQQ_END_DATE_C`, `SBQQ_SEGMENT_START_DATE_C`, `SBQQ_SEGMENT_END_DATE_C`, `SBQQ_TERMINATED_DATE_C`, `CREATED_DATE`, `CREATED_BY_ID`.
- Quantity and price: `SBQQ_QUANTITY_C`, `ORIGINAL_MINIMUM_QUANTITY_C`, `FREE_USAGE_QUANTITY_C`, `OVERRIDE_NET_UNIT_C`, `UNPRORATED_NET_PRICE_C`.
- Billing settings: `SBQQ_PRICING_METHOD_C` ('Block' = flat), `SBQQ_BILLING_FREQUENCY_C` (Monthly | Quarterly | Semiannual | Annual; NULL = Monthly), `BILLING_QTY_C` ('Fixed' | 'Tenant'), `ACTIVE_PRO_C`, `EXIT_RAMP_C`, `BILLING_IN_SF_AND_NGB_C`.
- Effective dates (segment dates take priority):
```sql
SUB_START        = COALESCE(s.SBQQ_SEGMENT_START_DATE_C, s.SBQQ_START_DATE_C)
SUB_END          = COALESCE(s.SBQQ_SEGMENT_END_DATE_C, s.SBQQ_END_DATE_C)
SUB_EFF_END_DATE = COALESCE(s.SBQQ_TERMINATED_DATE_C, s.SBQQ_SEGMENT_END_DATE_C, s.SBQQ_END_DATE_C)
IS_ACTIVE_TODAY  = SUB_START <= CURRENT_DATE() AND SUB_EFF_END_DATE >= CURRENT_DATE()
```
- Joins: `c.ID = s.SBQQ_CONTRACT_C`; `p.ID = s.SBQQ_PRODUCT_ID_C`; `oi.ID = s.SBQQ_ORDER_PRODUCT_C` then `o.ID = oi.ORDER_ID`; `cu.ID = s.CREATED_BY_ID`.

**VW_SALESFORCE_CONTRACT (~145K).** `ACCOUNT_ID`, `ORDER_BDOM_C` (the BDOM for NGB), multi-tenant `IS_MASTER_ORDER_C`, `IS_CHILD_CONTRACT_C`, `MULTI_TENANT_DEAL_C`, `MULTI_TENANT_TYPE_C`, `WHO_TO_BILL_C` ('Parent' …), `ST_MASTER_CONTRACT_C` (→ master contract). Renewal: `SBQQ_RENEWAL_OPPORTUNITY_C`, `STATUS`, `START_DATE`, `END_DATE`. Joins: `a.ID = c.ACCOUNT_ID`; `mc.ID = c.ST_MASTER_CONTRACT_C`; `ro.ID = c.SBQQ_RENEWAL_OPPORTUNITY_C`.

**VW_SALESFORCE_PRODUCT_2 (~1.1K).** `PRODUCT_CODE` (join key to Xref), `NAME`, `ST_PRODUCT_CODE_C`, `PRODUCT_CATEGORY_C`, `PRODUCT_SEGMENT_C`, `NBRLY_GROUP_C` (slab pricing), `TIER_QUANTITY_MINIMUM_C`, `TIER_QUANTITY_MAXIMUM_C`. `ST_CHARGE_TYPE_C`: Recurring - No Usage | Recurring - Usage + Min | Recurring - Usage | Usage | One-Time | Non-Billable. `SBQQ_BILLING_TYPE_C`: Advance | Arrears (blank = Arrears).

**VW_SALESFORCE_ORDER (~700K) / VW_SALESFORCE_ORDER_ITEM (~2.6M).**
- Order: links `ACCOUNT_ID`, `OPPORTUNITY_ID`, `MASTER_ORDER_C`; type and status `ORDER_NUMBER`, `STATUS`, `TYPE`, `ORDER_TYPE_C`, `CONTRACT_TRANSITION_C` (CSA / M2M); multi-tenant `IS_MASTER_ORDER_C`, `MULTI_TENANT_DEAL_C`, `WHO_TO_BILL_NRR_C`; flags and dates `IS_SYSTEM_AMEND_C`, `MANUAL_STANDALONE_ORDER_C`, `BLNG_BILLING_DAY_OF_MONTH_C` (text), `ACTIVATED_DATE`, `EFFECTIVE_DATE`.
- Order item: links `ORDER_ID`, `PRODUCT_2_ID`, `ORIGINAL_ORDER_ITEM_ID`, `SBQQ_SUBSCRIPTION_C`, `AMENDMENT_BATCH_C`; dates `SERVICE_DATE`, `END_DATE`, `SBQQ_TERMINATED_DATE_C`; quantity and price `UNIT_PRICE`, `QUANTITY`, `OVERRIDE_NET_UNIT_C`, `BLNG_INCLUDED_USAGE_C`; flags `IS_SYSTEM_AMENDMENT_C`, `BLNG_HOLD_BILLING_C`, `BILLING_ENABLED_IN_SF_C`, `IS_DELETED`; other `WD_ORDER_ITEM_REF_ID_C`, `MERCHANT_ID_C`.
- In NGB, order items are used for one-time billing, manual lines, the order type of a subscription (Amendment / Re-Quote …), and delayed-billing transitions. Joins: `ord.ID = oi.ORDER_ID`; `mo.ID = o.MASTER_ORDER_C`.
- `BLNG_BILLING_ACCOUNT_C` vs `ACCOUNT_ID`: when the billing account is populated it owns the posted invoices; otherwise invoices follow the order's account.
- `IS_SYSTEM_AMEND_C`: FALSE = original contractual order tied to the CSA / normal validation. TRUE with `MANUAL_STANDALONE_ORDER_C = TRUE` = manually created order for billing. TRUE otherwise = temporary system-amend order used to generate Salesforce invoices: **exclude** from the contractual order list.
- `IS_MASTER_ORDER_C`: FALSE = child order (should generate an invoice). TRUE = master/parent order (not billed unless `WHO_TO_BILL_NRR_C = 'Parent'`).

**VW_SALESFORCE_USAGE_BATCH_RECORD_C (~11M).** One row per usage record. `TENANT_ID_C`, `PRODUCT_CODE_C`, `USAGE_START_DATE_C`, `USAGE_END_DATE_C`, `QUANTITY_C`, `BILL_IMMEDIATELY_C`, `STATUS_C` (Published | Processing | Failed | Completed), `MESSAGE_C`, `AMENDMENT_BATCH_C`, `CREATED_DATE`. Join to subscription or line: `TENANT_ID_C + PRODUCT_CODE_C = USAGE_PRODUCT_CODE + USAGE_START_DATE_C`, where:
```sql
USAGE_PRODUCT_CODE = CASE WHEN ST_PRODUCT_CODE_C='ST_Legacy_13' THEN 'ST_Legacy_0'
                          WHEN PRODUCT_SEGMENT_C='Live Voice' THEN 'Call'
                          WHEN PRODUCT_SEGMENT_C='Live Chat'  THEN 'Chat'
                          ELSE ST_PRODUCT_CODE_C END
```
Deduplication: when `BILL_IMMEDIATELY_C = FALSE`, keep the first record per tenant, start date and product code (`ROW_NUMBER() ... ORDER BY CREATED_DATE, ID = 1`); keep all `BILL_IMMEDIATELY_C = TRUE` rows. Call and Chat are validated separately against Schedule Engine data.

**Other PUBLIC views.**

| View | Grain | Key fields and joins |
|---|---|---|
| VW_SALESFORCE_OPPORTUNITY (~429K) | opportunity | `ACCOUNT_ID`, `STAGE_NAME`, `IS_CLOSED`, `IS_WON`, `CLOSE_DATE`, `DISPOSITION_CODE_C`, `CLOSED_LOST_DETAIL_C`; renewal via `CONTRACT.SBQQ_RENEWAL_OPPORTUNITY_C` |
| VW_SALESFORCE_OPPORTUNITY_CHILD_ASSOCIATION_C (~20K) | MT child link | `OPPORTUNITY_C`, `PARENT_ACCOUNT_C`, `ACCOUNT_C`, `ORDER_C`, `CHILD_ORDER_C`, `PRODUCT_GROUP_C`, `MIN_COMMIT_C`, `IS_ACTIVE_C` |
| VW_SALESFORCE_SBQQ_QUOTE_C (~208K) | quote | `SBQQ_OPPORTUNITY_2_C`, `SBQQ_PRIMARY_C`, `SBQQ_STATUS_C`, `IS_DELETED`; `q.SBQQ_OPPORTUNITY_2_C = opp.ID AND q.SBQQ_PRIMARY_C AND NOT q.IS_DELETED` |
| VW_SALESFORCE_SBQQ_QUOTE_LINE_C (~932K) | quote line | `SBQQ_QUOTE_C`, `SBQQ_PRODUCT_C`, `SBQQ_QUANTITY_C`, `SBQQ_NET_PRICE_C` (sold unit price), `LAST_MODIFIED_DATE`, `IS_DELETED` |
| VW_SALESFORCE_CASE (~3.15M) | case | `ACCOUNT_ID`, `TENANT_ID_C`, `STATUS`, `PRODUCT_TYPE_C`, `ACTUAL_CHURN_DATE_C` (churn) |
| VW_SALESFORCE_USER (~84K) | user | `NAME`, `DEPARTMENT`, `TITLE`. "Created by Billing user" = `DEPARTMENT ILIKE '%Billing%' OR TITLE ILIKE '%Billing Analyst%'` |
| VW_SALESFORCE_ONBOARDING_C (~209K) | onboarding | `ACCOUNT_C`, `CLIENT_KEY_C`, `RECORD_TYPE_ID`, `ONBOARDING_STATUS_C` (SE: 'Pro Product Onboarding' and status in Deployed/Live/Success) |
| VW_SALESFORCE_AMENDMENT_BATCH_C (~603K) | usage → amendment job | `TENANT_ID_C`, `PRODUCT_CODE_C`, `CONTRACT_C`, `ORDER_PRODUCT_C`, `TENANT_USAGE_C`, `TENANT_SUMMARY_C`, `USAGE_BATCH_RECORD_C`, `STATUS_C` (… ERROR), `MESSAGE_C` |
| VW_SALESFORCE_TENANT_USAGE_C (~8.9M) | processed usage event | `ORDER_PRODUCT_C`, `TENANT_SUMMARY_C`, `ST_PRODUCT_CODE_C`, `QUANTITY_C`, `BILLABLE_QUANTITY_C`, `BILL_IMMEDIATELY_C` |
| VW_SALESFORCE_TENANT_SUMMARY_C (~2.0M) | tenant x order product x period | `TENANT_ID_C`, `ORDER_PRODUCT_C`, `SUBSCRIPTION_C`, `SUMMARY_START/END_DATE_C`, `CURRENT_USAGE_C`, `CONTRACTED_MINIMUM_C`, `IS_ACTIVE_C`, `IS_CHILD_TENANT_C` |
| VW_SALESFORCE_RATE_ADJUSTMENT_C (~4.7K) | pricing rule | `ACCOUNT_C`, `PRODUCT_C`, `TYPE_C`, `RENEWAL_UPLIFT_C`, `FX_RATE_C`, `START/END_DATE_C`, `ACTIVE_C` |
| VW_SALESFORCE_RECORD_TYPE | record type | `ID`, `NAME` |

## 4. SF Billing (legacy): `DSV_WAREHOUSE.FINANCE`

Use only for invoices issued before a tenant's `NGB_ENABLED_C` date, or accounts still on Salesforce Billing.

| View | Grain / key fields |
|---|---|
| VW_SALESFORCE_BLNG_INVOICE_C (~586K) | invoice: `BLNG_ACCOUNT_C`, `BLNG_INVOICE_DATE_C`, `BLNG_INVOICE_STATUS_C` (Posted/Draft/Cancelled/Error/Rebilled…), `BLNG_SUBTOTAL_C`, `BLNG_TOTAL_AMOUNT_C`, `BLNG_BALANCE_C`, `DESCRIPTION_C`, `IS_DELETED`, `_FIVETRAN_DELETED` |
| VW_SALESFORCE_BLNG_INVOICE_LINE_C (~2.1M) | line: `BLNG_INVOICE_C`, `ORDER_LINE_RECORD_ID_C` (→ ORDER_ITEM), `BLNG_PRODUCT_C`, `BLNG_START/END_DATE_C`, `BLNG_QUANTITY_C`, `BLNG_UNIT_PRICE_C`, `BLNG_CALCULATED_QUANTITY_C` (proration), `BLNG_SUBTOTAL_C`, `INVOICE_TYPE_C` (Full/Incremental), `TIER_NAME_C`, `BLNG_USAGE_SUMMARY_C` |
| VW_SALESFORCE_BLNG_USAGE_SUMMARY_C | usage summary: `BLNG_ORDER_PRODUCT_C`, `BLNG_SUMMARY_START/END_DATE_C` (+ OVERRIDE_), `BLNG_BILLED_QUANTITY_C`, `BLNG_UNBILLED_QUANTITY_C`, `BLNG_STATUS_C` |
| VW_SALESFORCE_BLNG_CREDIT_NOTE_C (~11.6K) | credit note: `BLNG_ACCOUNT_C`, `BLNG_RELATED_INVOICE_C`, `BLNG_STATUS_C`, `CREDIT_NOTE_TYPE_C`, `REASON_C`, `BLNG_TOTAL_AMOUNT_C`, `BLNG_ALLOCATIONS_C` |
| VW_SALESFORCE_BLNG_CREDIT_NOTE_LINE_C (~11.9K) | credit note line: `BLNG_CREDIT_NOTE_C`, `BLNG_INVOICE_LINE_C`, `BLNG_PRODUCT_C`, `BLNG_SUBTOTAL_C` |

## 5. Fintech sources

- **`TENANT_DATA.DBO.NAMEDVALUE`**: filter `name = 'Configuration'`; `value` is JSON. Price path `Billing.Products[].ProductItems[].FlatFeePeriods[]` with `Fee`, `MinimumNumToCharge`, `EffectiveDate`; product-level `Active` must be true. Always filter on `name`.
- **`VW_SALESFORCE_ONBOARDING_C`**: `NAME`, `MERCHANT_ID_C`, `PORTAL_USERNAME_C`, `ONBOARDING_STATUS_C`, `RECORD_TYPE_ID` (Payments Onboarding, Financing Onboarding). Order items and orders link by `ONBOARDING_C`. `VW_SALESFORCE_ORDER_ITEM.MERCHANT_ID_C` is used for Fintech keys.

Full Fintech rules: `fintech.md`.
