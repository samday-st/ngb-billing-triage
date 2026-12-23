# Fintech billing rules and checks (MRP and Profitstars)

Contents: [1 Scope](#1-overview--scope) · [2 Definitions](#2-key-definitions) · [3 Data sources](#3-data-sources) · [4 Price comparison](#4-check-1-price-comparison-st-portal-vs-salesforce) · [5 Duplicate orders](#5-check-2-duplicate-order-detection) · [6 Missing subscription](#6-check-3-missing-subscription-investigation) · [7 Usage pre-check](#7-check-4-usage-pre-check-data-received-from-anna) · [8 Open items](#8-open-items-unconfirmed-do-not-guess)

Use this file for any question or check on `ST_Product_1` to `ST_Product_10`. These products follow the rules below instead of the general subscription checks. Product list: `reference-data/fintech_product.csv` (columns `Id`, `Name`, `ST_ProductCode__c`, `ProductCode`). Read names and codes from it; never hard-code product names in answers.

## 1. Overview and scope

- Products in scope: Membership Renewal Protection (**MRP**) and Profitstars (**PS**), billed as `ST_Product_1` to `ST_Product_10`.
- Category: the general enriched templates treat Fintech as `PRODUCT_CATEGORY_C IN ('Platform-Payments','Platform-Financing')` and flag it as excluded. Use the Fintech queries here for Fintech checks.
- Billing system: NextGen Billing tenants (`Account.CORE_BILLING_SYSTEM_C = 'NextGen Billing'`).

### 1.1 Product families

| Family | Code | Fee type | Merchant ID source |
|---|---|---|---|
| MRP | `ST_Product_1` | Recurring fee, quantity always 1 | Own Merchant ID on the order item |
| MRP | `ST_Product_2` | Usage-based | Order item; if blank, the `ST_Product_1` line on the same order |
| PS | `ST_Product_3` | Recurring fee, quantity always 1 | Own Merchant ID on the order item |
| PS | `ST_Product_4` to `ST_Product_10` | Usage-based (7 codes) | Order item; if blank, the `ST_Product_3` line on the same order |

10 codes: MRP has 2, PS has 8 (1 service fee plus 7 usage-based). The product table is the authority. Fee type per code is derived from review answers; confirm against the Fee Type column once it exists in the product table.

## 2. Key definitions

| Topic | Rule |
|---|---|
| Billing month | Calendar month, processed in arrears. Usage accrued in October is received and billed in November, around the **10th**. A few days' delay is not a defect. |
| Active subscription | Active for the usage month being billed. For October: start on or before 1 Oct and end on or after 31 Oct. Also `IS_SYSTEM_AMENDMENT_C = FALSE`, `END_DATE > today`, not terminated (or terminated in the future), parent order `STATUS = 'Activated'`. |
| Merchant ID / Owner ID | The same value. |
| Composite key | **PS:** Tenant ID + Merchant ID (+ product code). **MRP:** Tenant ID (+ product code). |
| Quantity | `ST_Product_1` and `ST_Product_3` always 1. Usage-based products take quantity from usage. |
| Pricing | No tier pricing. Expected = quantity x unit price. Unit price = `OVERRIDE_NET_UNIT_C`, else `UNIT_PRICE`. |
| Valid onboarding record | Record type `Payments Onboarding` or `Financing Onboarding`; `MerchantID__c` and `Tenant_Id__c` not blank; `Onboarding_Status__c` = Live or Pending ST Live. |
| Onboarding name match | Name contains `card`, `check` or `Adyen` (contains match). MRP uses Credit Card and Adyen. PS uses Check. |
| Usage load date and cutoff | Usage is normally loaded by the **7th** of each month. Each run takes a cutoff date parameter; the ST team confirms all usage is loaded before the cutoff, and the check runs only after that. |

## 3. Data sources

| Source | Object | Used for |
|---|---|---|
| ST portal config | `TENANT_DATA.DBO.NAMEDVALUE` where `name = 'Configuration'`; JSON path `Billing.Products[].ProductItems[].FlatFeePeriods[]` | Price (`Fee`), quantity (`MinimumNumToCharge`), effective date (`EffectiveDate`), product `Active` flag. Always filter on `name` (32M rows). |
| Salesforce via Snowflake | `VW_SALESFORCE_ORDER_ITEM`, `_ORDER`, `_ACCOUNT`, `_PRODUCT_2`, `_SBQQ_SUBSCRIPTION_C`, `_CONTRACT`, `_ONBOARDING_C` | Active orders, prices, merchant IDs, onboarding records |
| Salesforce SOQL | `Usage_Batch_Record__c`, `Onboarding__c`, `SBQQ__Subscription__c` | Usage, onboarding and active subscription pulls (3.1). Handoff only: you cannot run SOQL. |
| NGB invoices | `FACT_NGB_INVOICE_LINE_ITEMS` via `sql/invoice-lines-enriched.sql` | Billed lines. A dedicated Fintech invoice query is not yet defined. |
| Usage from Anna | Two Snowflake tables (one MRP, one PS; names to be confirmed) | Usage pre-check (Check 4) |

### 3.1 Salesforce pulls (SOQL, handoff only)

You cannot run these. Give them to the user when a check needs the data and Snowflake does not have it. Replace `<USAGE_MONTH_START>` and `<USAGE_MONTH_END>` (format `YYYY-MM-DD`, no quotes) with the usage month being billed.

Usage batch records:
```sql
select Id, Tenant_Id__c, Product_Code__c, Quantity__c, Status__c, Message__c, Payload__c
from Usage_Batch_Record__c
where Product_Code__c in ('ST_Product_1','ST_Product_2','ST_Product_3','ST_Product_4','ST_Product_5','ST_Product_6','ST_Product_7','ST_Product_8','ST_Product_9','ST_Product_10')
and Usage_Start_Date__c >= <USAGE_MONTH_START>
and Usage_End_Date__c <= <USAGE_MONTH_END>
and CreatedDate = THIS_MONTH
and Billing_Enabled__c != null
and Billing_Enabled__c != 'Schedule Engine'
order by Tenant_Id__c, Product_Code__c
```

Onboarding records:
```sql
SELECT Id, Name, Tenant_Id__c, MerchantID__c, Onboarding_Status__c
FROM Onboarding__c
WHERE (RecordType.Name = 'Payments Onboarding' OR RecordType.Name = 'Financing Onboarding')
AND MerchantID__c != null
AND Tenant_Id__c != null
AND (Name LIKE '%card%' OR Name LIKE '%check%' OR Name LIKE '%Adyen%')
AND (
    Account__r.Core_Billing_System__c = 'NextGen Billing'
    OR (Account__r.Billing_Enabled__c != null
        AND Account__r.Billing_Enabled__c != 'Schedule Engine'
        AND Account__r.Billing_Disabled__c EXCLUDES ('ST Disabled'))
)
ORDER BY Tenant_Id__c, MerchantID__c
```

Active subscriptions:
```sql
SELECT Id, SBQQ__OrderProduct__c, SBQQ__OrderProduct__r.OrderId,
    SBQQ__OrderProduct__r.Order.Account.Tenant_ID__c,
    SBQQ__OrderProduct__r.Merchant_Id__c,
    SBQQ__OrderProduct__r.Product2.Name,
    SBQQ__OrderProduct__r.Override_Net_Unit__c,
    SBQQ__OrderProduct__r.Product2.ST_ProductCode__c
FROM SBQQ__Subscription__c
WHERE SBQQ__OrderProduct__r.Product2.ST_ProductCode__c IN ('ST_Product_1','ST_Product_2','ST_Product_3','ST_Product_4','ST_Product_5','ST_Product_6','ST_Product_7','ST_Product_8','ST_Product_9','ST_Product_10')
AND SBQQ__OrderProduct__r.Order.Is_System_Amend__c = FALSE
AND SBQQ__OrderProduct__r.EndDate > TODAY
AND (SBQQ__TerminatedDate__c = NULL OR SBQQ__TerminatedDate__c > TODAY)
AND SBQQ__OrderProduct__r.Order.Status = 'Activated'
```

## 4. Check 1: price comparison, ST portal vs Salesforce

**Purpose.** Compare the price in the ServiceTitan tenant billing configuration with the price on active Salesforce orders for MRP and PS. Output flags matches, price mismatches, and records existing on one side only. **Query:** `sql/fintech-price-comparison.sql`.

**Grain.** One row per Tenant ID + Product after a FULL OUTER JOIN of ST and SF. A tenant and product can return more than one row when it has several active SF order items, or when several ST flat-fee periods share the latest effective date.

**ST side (`cte_st`).**
1. Parse `NAMEDVALUE.value` as JSON (`TRY_PARSE_JSON`) where `name = 'Configuration'`.
2. Flatten `Billing.Products > ProductItems > FlatFeePeriods` (outer flatten).
3. Keep `Product.Name IN ('Membership Renewal Protection','Profitstars')` and `Product.Active = true`.
4. `product = TRIM(Product.Name + ' ' + ProductItem.Name)`. It must equal Salesforce `Product2.Name` (the `Name` column of `fintech_product.csv`).
5. `st_price = FlatFeePeriod.Fee`; `st_quantity = MinimumNumToCharge`; `st_effective_from = EffectiveDate`.
6. Keep only the latest effective period per tenant and product (`DENSE_RANK() ... ORDER BY st_effective_from DESC = 1`). Ties are kept.

**SF side (`cte_sf`).** Order Item > Order > Account > Product (inner); subscription via `SBQQ_ORDER_PRODUCT_C = OrderItem.ID` (left). Filters: `ST_PRODUCT_CODE_C IN ('ST_Product_1'..'ST_Product_10')`, `IS_SYSTEM_AMENDMENT_C = FALSE`, `END_DATE > today`, `SBQQ_TERMINATED_DATE_C` null or future, `Order.STATUS = 'Activated'`. Price: `sf_price = COALESCE(OVERRIDE_NET_UNIT_C, UNIT_PRICE)`. The NextGen Billing filter (`CORE_BILLING_SYSTEM_C = 'NextGen Billing' OR BILLING_ENABLED_IN_SF_C = TRUE`) is commented out in this query while Check 2 applies it. UNCONFIRMED which is intended: say so when reporting counts.

**Match and status.** Join on `tenant_id` and the exact product string; `price_diff = sf_price - st_price`. Evaluate in this order:

| Condition | `compare_status` | Handling |
|---|---|---|
| No ST record | Missing in ST | Review. Salesforce bills a product the ST portal does not have configured. |
| No SF record | Missing in SF | Ignore. It may not be an active subscription. If the SKU is inactive in the ST portal, do not bill it and note the reason. |
| `st_price = sf_price` | Match | None |
| Otherwise | Price Mismatch | Report in the Price Mismatch block (layout not defined; use the output columns below). |

**Output columns.** `tenant_id`, `tenant_name`, `account_id`, `core_billing_system`, `account_billing_enabled`, `account_billing_disabled`, `product`, `tenant_product_key`, `st_price`, `sf_price`, `price_diff`, `compare_status`, `st_quantity`, `sf_quantity`, `st_effective_from`, `sf_unit_price`, `sf_override_net_unit`, `st_product_code`, `order_id`, `order_number`, `order_item_id`, `subscription_id`, `sub_override_net_unit`, `merchant_id_c`, `service_date`, `end_date`. In Slack, show only the rows for the tenant asked about, and only the columns that carry the finding.

Run it with a tenant filter (see the comment at the top of the SQL file). It scans the full NAMEDVALUE configuration set otherwise.

## 5. Check 2: duplicate order detection

**Purpose.** Find active, billable Fintech order items where the same tenant has the same product for the same merchant (and, for `ST_Product_3` to `10`, the same portal username) on more than one Activated order. Duplicates can cause double billing and are fixed in Salesforce. **Query:** `sql/fintech-duplicate-order.sql`.

**Inclusion criteria.**
1. `Product2.ST_ProductCode__c` is `ST_Product_1` to `ST_Product_10`.
2. `IS_SYSTEM_AMENDMENT_C = FALSE`.
3. `END_DATE > today`.
4. `SBQQ_TERMINATED_DATE_C` null or in the future.
5. `Account.CORE_BILLING_SYSTEM_C = 'NextGen Billing'` or `BILLING_ENABLED_IN_SF_C = TRUE`.
6. Parent order `STATUS = 'Activated'`.

**Effective Merchant ID.** When a product line has no Merchant ID, take it from the Service Fee line on the same order (`MAX()` if more than one). `MERCHANT_ID_SOURCE` shows where it came from.

| Product | Fallback | `MERCHANT_ID_SOURCE` |
|---|---|---|
| `ST_Product_1`, `ST_Product_3` | None (own Merchant ID) | Order Item |
| `ST_Product_2` | `ST_Product_1` on the same order | Service Fee (same order) |
| `ST_Product_4` to `10` | `ST_Product_3` on the same order | Service Fee (same order) |
| Any | No Merchant ID found | Missing |

**Onboarding record, key and rule.**
- Onboarding record: the one linked to the order item (`ONBOARDING_C`); if none, the order's onboarding record. Do not join onboarding on account + merchant: that matched every onboarding record for the merchant and produced false duplicates.
- `DUP_KEY` for `ST_Product_1` and `2`: Tenant ID | Product Code | Effective Merchant ID.
- `DUP_KEY` for `ST_Product_3` to `10`: Tenant ID | Product Code | Effective Merchant ID | Portal Username. Nulls become an empty string, so items with a missing value group together.
- Rule: `DUP_ORDER_COUNT = COUNT(DISTINCT ORDER_ID)` per `DUP_KEY`. Return a row only when the count is above 1. Repeated lines on the same order are not duplicates.
- Additional check: if the same onboarding record has two active order records, treat it as an actual duplicate.

**Output.** One row per order item x matching contract x matching subscription, so a one-to-many join can return more than one row per item. Key columns: `ID`, Tenant ID, product code, `MERCHANT_ID_C`, `EFFECTIVE_MERCHANT_ID`, `MERCHANT_ID_SOURCE`, product name, order ID / number / status, `SERVICE_DATE`, `END_DATE`, `QUANTITY`, `SBQQ_TERMINATED_DATE_C`, `OVERRIDE_NET_UNIT_C`, contract, subscription, onboarding name / merchant / portal username, `DUP_KEY`, `DUP_ORDER_COUNT`.

**Action on a duplicate.** The review answer is still blank. **Report only. Do not recommend void or credit.** Escalate to Billing Ops if the user wants it fixed.

## 6. Check 3: missing subscription investigation

Use when a usage or onboarding record has no matching active subscription.
1. **OB ID identification and validation.** Find the onboarding (OB) ID with the composite key (**PS** = Tenant ID + Merchant ID; **MRP** = Tenant ID). Check whether it is already linked to another order.
2. **Subscription termination audit.** Identify who terminated the subscription and pull the Admin Comment from the Order Item. Active-subscription queries do not return terminated subscriptions, so fetch the latest order and contract for the key along with the person who terminated it. Who terminated it may not be in Snowflake: if not, give the `OrderItemHistory` / `SBQQ__Subscription__History` SOQL from `salesforce-history-soql.md`.
3. **Actual missing subscription.** After steps 1 and 2, list the subscriptions that are genuinely missing. Everything else is explained (terminated, linked to another order, or inactive in the ST portal).

## 7. Check 4: usage pre-check (data received from Anna)

1. Two Snowflake tables (one MRP, one PS) hold the usage data received from Anna. Table names: UNCONFIRMED. Ask the user for them.
2. Usage is generally loaded by the **7th**. Use the cutoff date parameter so the ST team can confirm the load is complete before the check runs.
3. Reconcile those records against the Salesforce usage batch records (3.1) to find missing or mismatched usage.
4. Comparison key: **PS** = Tenant ID + Merchant ID + product code. **MRP** = Tenant ID + product code.
5. Late, zero or negative usage and re-runs of the same batch are not yet defined. Handle through the cutoff date and flag for review.

## 8. Open items (UNCONFIRMED: do not guess)

- Fee type (recurring vs usage) for `ST_Product_2` and `4` to `10` is assumed; confirm against the product table.
- A Fintech invoice query (billed lines) is not yet defined.
- Names of the two Anna usage tables (MRP, PS) are to be confirmed.
- Action on a confirmed duplicate order (void or credit) is not defined: report only; escalate to Billing Ops.
- The price comparison's NextGen Billing filter is commented out (section 4).
- The report layout for the Price Mismatch block is not defined.
