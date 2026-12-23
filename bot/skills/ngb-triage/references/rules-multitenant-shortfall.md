# Multi-tenant deals and shortfall (Category 4)

## A. Structure
- **Master (Parent) account:** holds master terms, payment methods and commitments. **Child accounts:** independent tenants linked to the parent.
- **Master order:** `Is_MasterOrder__c = TRUE` and `MultiTenantDeal__c = TRUE`; sets the aggregate commitment, discount tiers and rates.
- **Child orders:** `Is_MasterOrder__c = FALSE`, `MultiTenantDeal__c = TRUE`. Child contracts point to the master contract (`Parent_Contract__c` / `Master_Contract__c`).

## B. Routing (set by Deal Desk)
- **Who to Bill = Parent:** all child recurring charges consolidate into one invoice on the Parent. **= Child:** each child gets its own recurring invoice; the master order generates no duplicate recurring invoice.
- **Who to Bill NRR = Parent:** one-time fees (GSP, onboarding, hardware) consolidate on the master order and bill as one invoice on the Parent; child orders carry no billable one-time lines. **= Child:** one-time lines split across child orders, one invoice per child; master order one-time lines are non-billable.

## C. Recurring and usage
- Recurring lines bill in advance on BDOM (Category 0). **Dual-invoicing guard:** master recurring billing is suppressed once children hold active allocations.
- Usage + Min products (Managed Technicians, Dispatch Pro, Phones Pro): Child Billed Qty = MAX(Child Minimum Commitment, Child Actual Usage). Excess above commitments is Category 2 OVERAGE, billed to the child(ren) that exceeded.
- Categories in MT deals: 0 ADVANCED (child, or parent if Who to Bill = Parent); 1 ARREARS (child); 2 OVERAGE (child); 3 MANUAL (parent or child); 5 CREDIT_ISSUANCE (parent or child; prepaid credit drawdowns). Category 5 billing rules are outside the pack.

## D. Shortfall engine
- **Purpose.** If child coverage does not meet the master commitment, the deficit is billed to the Parent as Category 4 SHORTFALL.
- **Scope.** Evaluated on the master's BDOM (BDOM = 1 runs on the 1st of the upcoming billing month). Products: Recurring - Usage + Min (Managed Technicians, Dispatch Pro, Phones Pro) and multi-tenant fixed recurring. Marketing Pro eligibility: **UNCONFIRMED** (not listed in the master).
- **Prerequisites.** Parent NGB-enabled, active, non-test; an active MT master contract with Original Minimum Quantity above 0; child contracts point to the master; subscriptions active on the run date.
- Child Coverage = sum of child allocated minimums (or counted quantities). Shortfall Gap = Master Minimum - Child Coverage. Shortfall Qty = MAX(0, Gap). Child floor = max active subscription minimum for the product on that child's contract.
- **Active Pro = true:** the child contributes MAX(usage, minimum); the parent contributes direct usage only. Expected Qty = MAX(Counted Qty - Free Qty, Master Original Minimum Qty). **Active Pro = false:** Expected Qty = MAX(0, Counted Qty - Free Qty) (minimums not enforced).
- **Amount** = Shortfall Qty x master override net unit price (fallback: master order item price).
- **Line metadata.** Category 4 / SHORTFALL, billed to Master Order / Parent, in advance on master BDOM alongside base recurring.

## E. Anti-double-billing
Once billed, shortfall capacity counts as paid. Child overage is suppressed until cumulative actual usage across locations exceeds the Master Minimum; only the net excess is billed as OVERAGE, to the child(ren) that incurred it.

## F. Monitor statuses
- **OK:** Gap <= 0. **COVERED:** Gap > 0 and a Category 4 line exists. **MISSING:** Gap > 0 and no Category 4 line.
- Quantity Difference = Actual Billed - Expected (negative = underbilled; positive = overbilled, child overage or duplicate lines).

## G. Constraints and open gaps
- Parent and ALL children must be NGB-enabled (`Core_Billing_System__c = 'NextGen Billing'`); no aggregation across legacy SF Billing children.
- Child usage products default to Quantity = 1; if usage feeds do not report, children risk underbilling (the `Child_Level_Minimum_Quantity__c` enhancement resolves into `OriginalMinimumQuantity__c`).
- Cash application gap: unapplied MT cash may leave invoices open; automated dunning is held.
- Tenant Management: link child tenants to the Master Order ID, not child order IDs.
- $0 ramp pricing or suppressed usage: shortfall quantity is recognised, but zero-dollar lines do not trigger alerts.
- Cycle cutoff: accounts migrating after the cycle's run date get no retroactive shortfall lines; manual one-time adjustments are created.
