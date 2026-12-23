# Marketing Pro advance billing rules (`ST_Product_11`)

Contents: [Source data](#source-data) · [1 Classification](#1-system-classification--data-contract) · [2 Advance quantity](#2-advance-quantity) · [3 Line categories](#3-invoice-line-item-categories) · [4 Timing](#4-timing-cadence--usage-ingestion) · [5 Pricing](#5-pricing) · [6 Overrides](#6-overrides-flags--suppression)

Covers advance billing quantity and timing for products whose name contains Marketing Pro. It does NOT cover unit rate, free quantity, slab, or the dollar rate on a tier; those rules are not in the pack (say so, and escalate if the dispute is about price). Arrears billing is out of scope. Fixed-price Marketing Pro lines, such as Standalone Reputation Management, use a separate pricing path and are out of scope.

## Source data
- Min committed quantity: subscription `ORIGINAL_MINIMUM_QUANTITY_C`. Free quantity: subscription free quantity.
- Usage quantity: for `ST_Product_Code` and tenant ID, on the billing date, with `BILL_IMMEDIATELY_C = FALSE`. For PBP products fetch usage with `ST_Product_Code = 'ST_Legacy_0'`.
- Multiple order items per `ST_ProductCode__c` (tiers). Product fields: `Tier_Quantity_Minimum__c` / `Tier_Quantity_Maximum__c`; the default tier has `Active_Pro__c = true`. Exactly one active default tier order item is expected.
- Marketing Pro: billed quantity is often 1; the eligible tier comes from usage; the default tier applies when no usage is received.

## 1. System classification and data contract

- **Product.** A subscription is Marketing Pro when the product name contains Marketing Pro. Phones Pro uses the same Active Pro switch below.
- **Charge types on this advance path:** `Recurring - Usage + Min` (st_charge_type = 4) and `Recurring - No Usage` (st_charge_type = 3), with billing type Advance. `Recurring - Usage` (st_charge_type = 5) is not eligible for an advance commitment line.
- **Tier ladder.** A product with `Tier_Quantity_Minimum__c` or `Tier_Quantity_Maximum__c` and an ST product code is pricing type Tiered. Every tier of the same family is one billing group. The family key is the product name before the first `(`, plus the ST product code. A renewal that splits the same family across effective dates stays in one group. The active band is the one whose own start and end contain the billing date.
- **Active Pro.** `OrderItem.Active_Pro__c` turns minimum usage on for a Marketing Pro Usage + Min line. First matching rule wins:
  1. Usage + Min or No Usage, and the name is not Marketing Pro and not Phones Pro: minimum usage on.
  2. Usage + Min or No Usage, name is Marketing Pro or Phones Pro, `Active_Pro__c` true: minimum usage on.
  3. No Usage, including a Marketing Pro line whose `Active_Pro__c` is false: minimum usage on.
  4. Otherwise (including Marketing Pro Usage + Min with `Active_Pro__c` false): minimum usage off.
- **Group driver.** If any tier in the group has minimum usage on, that tier is the base subscription. The contract minimum in the formula is the highest `OriginalMinimumQuantity__c` in the group.
- **Source of usage.** Usage feeds originate from ServiceTitan usage microservices and data platform pipelines, ingested into NGB's consumption table keyed by product code and tenant ID.

## 2. Advance quantity

The advance line uses DetermineAdvanceMinimumCommitmentV2. Usage on the billing day is usage whose start or end date is the billing day and whose created date is that same day. The billing day is the later of the advance-period start and the subscription start. A later day is not substituted for a missing billing-day snapshot.

**Minimum usage on:**
- `Advance Quantity = MAX(Contract Minimum, Usage on the billing day)`. No billing-day usage: Contract Minimum.
- If that quantity came from the contract minimum and is below the Active Pro band's Tier Quantity Minimum, raise it to that band's minimum. If no band in the group has Active Pro, raise it to the lowest band minimum on the ladder.

**Minimum usage off** (Marketing Pro Usage + Min with Active Pro false):
- `Advance Quantity = Usage on the billing day`. No billing-day usage: 0 and no advance line is created.

**Band on the advance line.** The tier whose minimum and maximum contain that quantity and whose subscription dates contain the billing date. If no band contains the quantity, use the Active Pro band active on that date. If neither exists, the advance calculation returns no charge.

**Invoice line quantity.** A non-proratable tier charges quantity 1 (the selected band). The usage quantity stored on that line is the advance quantity when the charge came from billing-day usage, and 0 when it came from the contract minimum. A proratable tier is usage type Seat, and the charged quantity follows the advance quantity.

## 3. Invoice line-item categories

- ADVANCED (Category 0): advance-billed commitment quantity from section 2.
- ARREARS (Category 1): arrears usage and consumption. Not covered.
- OVERAGE (Category 2): consumption for the prior period (section 4). Recurring - No Usage is not eligible.
- MANUAL (Category 3): standalone manual order lines.
- SHORTFALL (Category 4): parent minimum-commitment shortfall (see `rules-multitenant-shortfall.md`).
- CREDIT_ISSUANCE (Category 5): prepaid credit issuance. Not covered.

## 4. Timing, cadence and usage ingestion

- **Advance on BDOM.** The advance period is the upcoming period starting on BDOM. The prior period, ending the day before BDOM, is the overage window.
- **Missing billing-day usage, minimum on:** advance quantity is the contract minimum, raised to the Active Pro band minimum when the contract minimum sits below it. NGB does not replace the billing day with a later day.
- **Missing billing-day usage, minimum off:** no advance line.
- **Late billing-day usage** (arrives after the billing day, `bill_immediately = false`): picked up by the deferred advance path. A deferred line is created only when the late quantity is higher than the quantity already used for the advance line. On that path, a contractual minimum below every band is raised to the lowest band minimum.
- **Prior-period consumption.** When overage is eligible, a separate line walks usage dates inside the prior period. Each date is matched to the band containing that day's quantity. An empty prior period charges the band whose tier minimum is 0. If the ladder has no 0 band, that consumption line adds no charge.

## 5. Pricing

The dollar rate on a band, free quantity, slab bands and fixed-price Marketing Pro products are not in the pack. The advance quantity selects the band; it is not a price.

## 6. Overrides, flags and suppression

- **Suppress usage (`is_suppress_usage = true`).** Marketing Pro on Usage + Min or No Usage still honors this flag. When usage is suppressed, incoming usage is not billed and the advance charge follows the minimum-usage rules in section 2.
- **Exception.** The flag is ignored only for `Recurring - Usage` (st_charge_type = 5), which does not take the advance path.
- **GMV and core products.** When the account has a GMV product, NGB sets suppress-usage on core products. Managed Tech is suppressed when it is the core product on that account.
- **Subscription boundary.** A subscription whose end date is earlier than its start date is skipped. Mid-period end dates clamp the window for advance and prior-period dates. A tier band is used only when the billing date falls inside that band's own start and end.
