# Recurring, one-time, manual, supersede, churn proof, proration

Contents: [Recurring usage](#recurring-usage) · [Recurring fixed](#recurring-fixed) · [One-time](#one-time-charges) · [Manual](#manual--bulk-invoices) · [Supersede and churn proof](#bundle-supersede--product-churn-proof) · [Expected amount and proration](#expected-amount--proration)

For the check-specific diagnostics (missed, duplicate, delayed billing and so on) see `rules-diagnostic-checks.md`.

## Recurring usage
`ST_CHARGE_TYPE_C = 'Recurring - Usage'`

- **General.** Billed in Arrears monthly on `ORDER_BDOM_C` or after `SUB_EFF_END_DATE`.
- **Billing quantity.** Sum usage quantity across the billing period regardless of `BILL_IMMEDIATELY_C`, for the `TENANT_ID` + `USAGE_PRODUCT_CODE` combination.
  - Fintech products (`PRODUCT_CATEGORY_C IN ('Platform-Payments','Platform-Financing')`): accumulate by `TENANT_ID + USAGE_PRODUCT_CODE + MERCHANT_ID` (or Location ID). Merchant ID = Owner ID. Recurring-fee products (`ST_Product_1`, `ST_Product_3`) always have quantity 1. No tier pricing. Full rules: `fintech.md`.
- **Unit price.** `OVERRIDE_NET_UNIT_C` on the subscription.
- **Proration.** None.
- **Billing period.** `Start = MAX(BDOM, SUB_START)`; `End = MIN(SUB_EFF_END_DATE, Billing date - 1 day)`.
- **Variations.**
  - Fintech: billing period is the calendar month (unless the subscription started or ended mid-month), billed on the **10th** of the month (a few days' delay is normal).
  - SE Live Services (`PRODUCT_SEGMENT_C IN ('Live Voice','Live Chat')`): calendar month (unless started or ended mid-month), billed on the **2nd** of the month (a few days' delay is normal).
- **Min commitment adjustment.**
  - Monthly: if an active subscription exists for the account with `ST_CHARGE_TYPE_C = 'Recurring - No Usage'`, subtract the billed minimum quantity from accumulated usage.
  - Annual: same adjustment, accumulated annually from `SUB_START`.

## Recurring fixed
`ST_CHARGE_TYPE_C = 'Recurring - No Usage'`

- Billed in Advance or Arrears per `SBQQ_BILLING_TYPE_C`, on `ORDER_BDOM_C` or after `SUB_EFF_END_DATE`.
- Multiple active subscriptions or order items are allowed; not usage-driven.
- Bill `SUM(QUANTITY x effective unit price)` across active subscriptions for the billing window; prorate by days in month when applicable.
- Block pricing (`SBQQ_PRICING_METHOD_C = 'Block'`): effective quantity = `QUANTITY / quoted quantity` (or `UNIT_PRICE x 1 x proration` when quantity is already at block level).

## One-time charges
`ST_CHARGE_TYPE_C = 'One-Time'`

- **Source.** Billed from `OrderItem` (`sql/orderitem-enriched.sql`), not subscriptions.
- **Timing and filters.** Billed once on the `OrderItem` creation date where `Order.IS_SYSTEM_AMEND_C = FALSE` and `UNIT_PRICE x QUANTITY <> 0`. **Orders in `Draft` status are also billed.**
- **Multi-tenant NRR.** `WHO_TO_BILL_NRR_C = 'Parent'`: one-time quantities consolidate on the Master Order and bill as one invoice on the Parent; child orders carry no billable one-time lines. `'Child'`: lines split across child orders, one invoice per child; Master Order one-time lines are non-billable (see `rules-multitenant-shortfall.md`). Edge cases beyond this: flag and escalate to Billing Ops / Deal Desk.

## Manual / bulk invoices
Billed from `OrderItem` where `Order.MANUAL_STANDALONE_ORDER_C = TRUE` and `Order.IS_SYSTEM_AMEND_C = TRUE`.

## Bundle supersede and product churn proof

**Bundle supersede.** Source: `DIM_DQ_NGBM_SUPERSEEDED_PRODUCTS`, or `reference-data/superceeded_product_mapping.csv`. If an account has an active superseding bundle (`AP0001` / `FO0001`), the superseded product groups must not stay active or bill separately for the same period (even a $0 bundle counts).

**Product churn proof.** A product is churned if ANY of these three match:
1. **Churn case.** `CASE.STATUS = 'Churned'` where `CASE.PRODUCT_TYPE_C`, mapped through `DIM_DQ_NGBM_CHURN_CASE_PRODUCT_MAP` (`reference-data/churn_case_product_type_mapping.csv`), matches the product's category or segment, effective as of `ACTUAL_CHURN_DATE_C`. Helper query: `sql/csa-and-churn-helpers.sql`.
2. **Closed Lost renewal.** Subscription terminated on or before the Run Date Anchor AND `Renewal Opportunity.STAGE_NAME = 'Closed Lost'` AND `CLOSED_LOST_DETAIL_C` or `DISPOSITION_CODE_C` is non-blank.
3. **Terminated amendment.** Subscription terminated on or before the Run Date Anchor AND the latest subscription `ORIGINAL_MINIMUM_QUANTITY_C = 0` AND `OrderItem.ORDER_TYPE_C = 'Amendment'`.

## Expected amount and proration

- **Fixed (`Recurring - No Usage`):** `UNIT_PRICE x IFF(PRICING_METHOD = 'Block', 1, QTY) x proration`.
- **Marketing Pro (`ST_Product_11`):** choose the tier band where usage sits between `TIER_QUANTITY_MINIMUM_C` and `TIER_QUANTITY_MAXIMUM_C` (per `rules-marketing-pro-advance.md`), then `expected = unit price x proration`.
- **Suppressed usage.** Core products for tenants in `reference-data/suppressed_tenants.csv`, and GMV tenants, bill Contract Minimum only.
- **Proration formula.**
  - Full month = `1`.
  - Partial month for `Recurring - No Usage` = `(overlap days + 1) / days in month` (capped at 1).
  - Partial month for all other charge types = `(overlap days + 1) / (365 / 12)` (capped at 1).
