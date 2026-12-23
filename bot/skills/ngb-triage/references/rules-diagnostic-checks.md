# Check-specific diagnostic rules

Use when the question is "was this billed?", "is this a duplicate?", "why late?", and similar. First resolve tenant, product, period and Run Date Anchor (SKILL.md section 3), run the matching template from `sql/`, then apply the check below.

- **Missed billing, regular.** Compare active subscriptions due on the Run Date Anchor (BDOM, or the final Arrears bill after termination) against `Invoice_Lines_Enriched` by `TENANT_ID + PRODUCT_GROUP + expected date`. Ignore historical BDOM when an active subscription exists. A deleted line for the same tenant + group + expected date is NOT a missed bill: flag it separately.
- **Missed billing, one-time.** Match `OrderItem_Enriched` (`IS_SYSTEM_AMEND_C = FALSE`, non-master, `UNIT_PRICE x QUANTITY <> 0`) by `IL_ORDER_ITEM_ID`, or by `TENANT_ID + PRODUCT_CODE + IL_START_DATE = SERVICE_DATE` (within 300 days, amount tolerance 0.10). Outcomes: `Missed`, `Amount Variance`, `Date Mismatch`, `Billed`.
- **Missed billing, usage.** `Expected = SUM(usage batch qty in cycle) x OVERRIDE_NET_UNIT_C`. Flag if variance is above 2 or no invoice line exists.
- **Missed billing, shortfall (Category 4).** See `rules-multitenant-shortfall.md`.
- **Duplicate billing.** Compare lines for the same `TENANT_ID + product identity` with overlapping dates. `start = start AND end = end` is `Duplicate`; otherwise `Overlapping`. Skip lines described as `re-invoice` or `SD-`. For invoice status, also exclude `REFUNDED` (default billed filter is `STATUS NOT IN ('CANCELLED')`).
- **Date check** (invoices created on the Run Date Anchor):
  - Gap: `DATEDIFF(day, prior_end, cur_start) - 1 > 0`.
  - Abnormal quantity: change above 10 units AND above 30%.
  - Abnormal unit price: change above 10% (excludes `ST_Product_11`).
  - Exclude expected changes (`IL_START_DATE = SUB_START` with order type `Amendment` / `Amend` / `Amend and Extend` / `Re-Quote`, or a new segment start) and invoices matching "shortfall".
- **Subtotal check.** Compare `IL_SUBTOTAL` with the expected amount from subscriptions for `Regular` lines (`Usage + Min` or `No Usage`). Flag when `|variance| > 3`.
- **Delayed billing.** A line created in the current month that belongs to an earlier period (`Advance start < month start` or `Arrears end < billing start`). Use finalised invoices only (`STATUS NOT IN ('CANCELLED','DRAFT','C_DRAFT','HOLD-POSTING')`). Buckets from `ORDER.CONTRACT_TRANSITION_C`: `CSA to CSA` or `M2M to CSA` = Bucket 1; `M2M to M2M` or `CSA to M2M` = Bucket 4; else Bucket 2&3.
- **Late subscription.** Subscription created after `SUB_START` (`Days_Late = DATEDIFF(day, SUB_START, CREATED_DATE)`) with no invoice line at `SUB_START`.
- **SE usage reconciliation.** Compare `SCHEDULE_ENGINE_EXT.SE_BILLING.LIVE_CALLS_AND_CHATS_V2` against SF usage summaries (`SE0072` Live Chat, `SE0073` Live Voice), accounting for monthly vs annual included usage. The master cites an 8-level validation cascade but does not list the levels: UNCONFIRMED. Escalate if a level-specific answer is needed.
- **Fintech checks** (price comparison, duplicate orders, missing subscription, usage pre-check): see `fintech.md`.

External reference queries for the team's Missed Billing, Incorrect Billing, Delayed Billing and SE reconciliation live outside this skill. Do not cite their logic unless the user supplies them.
