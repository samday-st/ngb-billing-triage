# Salesforce object dictionary (production field names)

Contents: [Chain](#chain) · [Account](#account) · [Opportunity](#opportunity) · [SBQQ__Quote__c](#sbqq__quote__c) · [SBQQ__QuoteLine__c](#sbqq__quoteline__c) · [Product2](#product2)

Use this to pick an object, join it, and avoid misreading fields that drive NextGen Billing or historical Salesforce Billing. The dictionary covers only Account, Opportunity, SBQQ__Quote__c, SBQQ__QuoteLine__c and Product2. Order, OrderItem, SBQQ__Subscription__c and Contract fields are not in it: UNCONFIRMED, never infer their fields from here (use `data-dictionary.md` for their Snowflake columns).

You cannot query Salesforce. This file is for reading Snowflake columns correctly and writing SOQL handoffs. Field history objects: see `salesforce-history-soql.md`.

## Chain

`Account` → `Opportunity` → `SBQQ__Quote__c` → `SBQQ__QuoteLine__c` → `Order` → `OrderItem` → `SBQQ__Subscription__c`

Historical Salesforce invoices hang off the order product: `blng__InvoiceLine__c.blng__OrderProduct__c` → `OrderItem`, and `blng__InvoiceLine__c.blng__Invoice__c` → `blng__Invoice__c`.

Side links:
- `SBQQ__QuoteLine__c.SBQQ__Product__c` and `OrderItem.Product2Id` → `Product2`.
- `SBQQ__QuoteLine__c.SBQQ__DiscountSchedule__c` and `SBQQ__Subscription__c.SBQQ__DiscountSchedule__c` → `SBQQ__DiscountSchedule__c` → `SBQQ__DiscountTier__c.SBQQ__Schedule__c`.
- `Usage_Batch_Record__c` has no lookup to `OrderItem`. Match `Tenant_Id__c` + `Product_Code__c` to the account tenant and `Product2.ST_ProductCode__c` (else `Product_Segment__c`, else `ProductCode`).
- `Case.AccountId` → `Account`. `Case.Tenant_ID__c` is text, not a lookup.

## Account

The customer and tenant. Query it first to resolve tenant ID, tenant name, parent, and which billing engine applies.

Fields: `Id`, `Name`, `Tenant_ID__c` (string), `Tenant_Name__c`, `ParentId` (→ Account), `Core_Billing_System__c` (picklist), `Hold_Billing__c` (boolean), `Suppress_Billing__c` (boolean), `Customer_Status_picklist__c`, `ChurnDate__c` (date), `SBQQ__TaxExempt__c`, `Bypass_Credit_Card_Surcharge__c`.

Do not misread:
- `Core_Billing_System__c`: `NextGen Billing` or `Salesforce Billing`. Blank is treated as Salesforce Billing by the Next-Gen sync. It chooses the engine. It is not `Billing_Enabled__c`.
- `Hold_Billing__c`: the Next-Gen sync maps `true` to InvoiceEnable and `false` to PaymentEnable. Do not treat `true` as "stop all invoices".
- `Suppress_Billing__c`: copied to Next-Gen as suppress usage. `true` means usage is not billed for that account.
- `Billing_Enabled__c` and `Billing_Disabled__c` are not on the Next-Gen account row. Do not use them to explain a Next-Gen invoice.

## Opportunity

The sales deal, including renewal. Query it for stage, close date, the primary quote, and whether this deal renews a contract. Next-Gen rating does not use the opportunity amount.

Fields: `Id`, `Name`, `AccountId`, `StageName`, `CloseDate`, `Amount`, `Type`, `SBQQ__PrimaryQuote__c` (→ Quote), `SBQQ__Renewal__c` (boolean), `SBQQ__RenewedContract__c` (→ Contract), `Prepayment_Charge_Amount__c`.

`SBQQ__PrimaryQuote__c` is the quote to follow. `SBQQ__Renewal__c = true` plus `SBQQ__RenewedContract__c` mark a renewal of that contract.

## SBQQ__Quote__c

The CPQ quote. Query it for term, type, status, and which quote was ordered. Use quote lines for product, quantity, dates and price.

Fields: `Id`, `Name`, `SBQQ__Account__c`, `SBQQ__Opportunity2__c`, `SBQQ__Primary__c`, `SBQQ__Status__c`, `SBQQ__Type__c`, `SBQQ__StartDate__c`, `SBQQ__EndDate__c`, `SBQQ__SubscriptionTerm__c`, `SBQQ__BillingFrequency__c`, `SBQQ__NetAmount__c`, `SBQQ__CustomerAmount__c`, `SBQQ__ListAmount__c`, `SBQQ__MasterContract__c`, `SBQQ__PricebookId__c`, `SBQQ__Ordered__c`.

`SBQQ__NetAmount__c` is the sold total. `SBQQ__ListAmount__c` and `SBQQ__CustomerAmount__c` are not. `SBQQ__Primary__c = true` is the opportunity's primary quote. `SBQQ__Ordered__c = true` means an order was created.

## SBQQ__QuoteLine__c

One sold product line on a quote: the commercial source of the order item.

Fields: `Id`, `Name`, `SBQQ__Quote__c`, `SBQQ__Number__c`, `SBQQ__Product__c` (→ Product2), `SBQQ__ProductCode__c`, `SBQQ__Quantity__c`, `Quantity_Annual__c`, `SBQQ__StartDate__c`, `SBQQ__EndDate__c`, `SBQQ__EffectiveStartDate__c`, `SBQQ__EffectiveEndDate__c`, `SBQQ__ListPrice__c`, `SBQQ__SpecialPrice__c`, `SBQQ__CustomerPrice__c`, `SBQQ__NetPrice__c`, `SBQQ__NetTotal__c`, `SBQQ__CustomerTotal__c`, `SBQQ__Discount__c`, `SBQQ__AdditionalDiscountAmount__c`, `SBQQ__ProrateMultiplier__c`, `SBQQ__ChargeType__c`, `SBQQ__BillingType__c`, `SBQQ__BillingFrequency__c`, `SBQQ__SubscriptionTerm__c`, `SBQQ__DiscountSchedule__c`, `SBQQ__RequiredBy__c`, `SBQQ__RenewedSubscription__c`, `SBQQ__UpgradedSubscription__c`, `Suppress_Billing__c`, `OSCPQ_Net_ARR__c`.

Do not misread:
- `SBQQ__NetPrice__c` is the sold unit price. `SBQQ__ListPrice__c`, `SBQQ__SpecialPrice__c` and `SBQQ__CustomerPrice__c` are not the billed unit price.
- `SBQQ__EffectiveStartDate__c` / `SBQQ__EffectiveEndDate__c` are dates after proration. `SBQQ__StartDate__c` / `SBQQ__EndDate__c` are the unadjusted line dates.
- `Suppress_Billing__c = true` means Next-Gen does not bill this line. Next-Gen also reads it from the quote line when the order product value is absent.
- `SBQQ__RequiredBy__c` points at the parent bundle line, not at the product.

## Product2

The product catalog. Query it to turn a nickname or `ST_ProductCode__c` into the product, and to read charge type, billing type and tier bounds.

Fields: `Id`, `Name`, `ProductCode`, `ST_ProductCode__c`, `Product_Segment__c`, `Family`, `IsActive`, `Product_Category__c`, `Product_Sub_Category__c`, `Product_Type__c`, `Core_Product__c`, `ST_Charge_Type__c`, `SBQQ__ChargeType__c`, `SBQQ__BillingType__c`, `SBQQ__BillingFrequency__c`.
