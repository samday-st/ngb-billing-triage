# Usage + Min advance billing rules

Apply to the data retrieved with the enriched templates in `sql/`. Scope: `ST_Charge_Type = Recurring - Usage + Min` with billing type `Advance`. Marketing Pro (`ST_Product_11`) is NOT here: see `rules-marketing-pro-advance.md`.

## Cross-cutting rules

| Topic | Rule |
|---|---|
| Advance vs arrears | Driven by product `SBQQ_BILLING_TYPE_C`. If blank and `ST_CHARGE_TYPE_C = 'Usage'`, treat as arrears. |
| Billing account | From `VW_SALESFORCE_ORDER_ITEM` to `VW_SALESFORCE_ORDER.BLNG_BILLING_ACCOUNT_C` when populated; otherwise the order's `ACCOUNT_ID`. |
| Billing order | Sequential by billing frequency, except one-time and usage-recurring charge types, and Phones Pro where `ACTIVE_PRO_C = FALSE`. |
| Renewal pricing | About 4% uplift is typical. Actuals come from the CSA. |
| Max Pro | Customers with active Max Pro order items must not also have active covered SKUs or invoices for the excluded list (`DIM_DQ_NGBM_SUPERSEEDED_PRODUCTS`, or `reference-data/superceeded_product_mapping.csv`). |

**Multiple subscriptions.** For `Recurring - Usage` and `Recurring - Usage + Min`, warn if more than one subscription is active as of the Run Date Anchor, and calculate from the latest one.

## 1. Source data
- Minimum committed quantity: `ORIGINAL_MINIMUM_QUANTITY_C` on the subscription.
- Free quantity: `FREE_USAGE_QUANTITY_C`.
- Usage quantity: quantity for the `ST_Product_Code` and `TENANT_ID` on the Run Date Anchor with `BILL_IMMEDIATELY_C = FALSE`. For PBP products (`ST_Legacy_13`) fetch usage with `ST_Product_Code = 'ST_Legacy_0'`.

## 2. Advance quantity
- `Billing Quantity = MAX(Contract Minimum, Usage on the billing day - Free Quantity)`.
- If no usage is recorded on the billing day, Advance Quantity = Contract Minimum. A later day's usage above that baseline is billed as a separate overage line (section 4).
- No minimum quantity is billed for Phones Pro (`PP`) products when `ACTIVE_PRO_C = FALSE`.

## 4. Timing, cadence and usage ingestion
- **Advance billing on BDOM.** Advance `Usage + Min` products run on the customer's Billing Day of Month (`ORDER_BDOM_C`) or the subscription effective start (`SUB_START`).
- **Missing billing-day usage.** The advance quantity is the contractual minimum.
- **Late billing-day usage.** Usage for the billing day that arrives later with `BILL_IMMEDIATELY_C = FALSE` is picked up by the deferred advance path ("no backward lookup" does not apply to that late snapshot).
- **Mid-cycle additions (`BILL_IMMEDIATELY_C = TRUE`).** A separate overage line is created only when `BILL_IMMEDIATELY_C = TRUE` and the new total is above the high-water mark (the advance baseline, or a higher mark already billed). Extra seats are prorated for the days left in the period. A replacement that does not raise the high-water mark is not billed.

## 5. Pricing
- `Billing unit price = OVERRIDE_NET_UNIT_C` on the subscription.

## 6. Overrides, flags and suppression
- **GMV and Core products.** When the account has an active GMV product (`Core_Roofing` / `Core_Construction`), products with `PRODUCT_CATEGORY_C = 'Core'` bill Contract Minimum only on the billing date (a manual order may be created later from an offline calculation).
- **Suppressed tenants.** Check `reference-data/suppressed_tenants.csv` (also surfaced as `SUPPRESSED_USAGE_TENANT` in `NGB_Subscriptions_Enriched`). Core products on listed tenants bill Contract Minimum only.
- **Subscription boundary.** A subscription whose effective end date is earlier than its start date is skipped. Mid-period end dates clamp the window used for advance and overage dates.

(Section 3 does not exist in the source rules.)
