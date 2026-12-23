# Salesforce field audit history: ready-to-run SOQL

Field change history is not replicated to Snowflake, and no Salesforce tool is available in this session. When a root cause depends on who or when a Salesforce record changed, give the user the exact query below for that record ID. The user runs it in Salesforce (Workbench, Developer Console or an authorised report). Do not claim you ran it.

Notes:
- `OldValue` and `NewValue` cannot be used in a `WHERE` clause.
- `OpportunityLineItem` has no history object.
- Replace the `:variable` with the 15 or 18 character record ID, in quotes.

| Object | History object | SOQL |
|---|---|---|
| Account | `AccountHistory` | `SELECT Id, AccountId, Field, OldValue, NewValue, CreatedDate, CreatedById, CreatedBy.Name FROM AccountHistory WHERE AccountId = :accountId ORDER BY CreatedDate DESC` |
| Opportunity | `OpportunityFieldHistory` | `SELECT Id, OpportunityId, Field, OldValue, NewValue, CreatedDate, CreatedById, CreatedBy.Name FROM OpportunityFieldHistory WHERE OpportunityId = :opportunityId ORDER BY CreatedDate DESC` |
| SBQQ__Quote__c | `SBQQ__Quote__History` | `SELECT Id, ParentId, Field, OldValue, NewValue, CreatedDate, CreatedById, CreatedBy.Name FROM SBQQ__Quote__History WHERE ParentId = :quoteId ORDER BY CreatedDate DESC` |
| SBQQ__QuoteLine__c | `SBQQ__QuoteLine__History` | `SELECT Id, ParentId, Field, OldValue, NewValue, CreatedDate, CreatedById, CreatedBy.Name FROM SBQQ__QuoteLine__History WHERE ParentId = :quoteLineId ORDER BY CreatedDate DESC` |
| Order | `OrderHistory` | `SELECT Id, OrderId, Field, OldValue, NewValue, CreatedDate, CreatedById, CreatedBy.Name FROM OrderHistory WHERE OrderId = :orderId ORDER BY CreatedDate DESC` |
| OrderItem | `OrderItemHistory` | `SELECT Id, OrderItemId, Field, DataType, OldValue, NewValue, CreatedDate, CreatedById, CreatedBy.Name FROM OrderItemHistory WHERE OrderItemId = :orderItemId ORDER BY CreatedDate DESC` |
| SBQQ__Subscription__c | `SBQQ__Subscription__History` | `SELECT Id, ParentId, Field, OldValue, NewValue, CreatedDate, CreatedById, CreatedBy.Name FROM SBQQ__Subscription__History WHERE ParentId = :subscriptionId ORDER BY CreatedDate DESC` |
| Contract | `ContractHistory` | `SELECT Id, ContractId, Field, OldValue, NewValue, CreatedDate, CreatedById, CreatedBy.Name FROM ContractHistory WHERE ContractId = :contractId ORDER BY CreatedDate DESC` |

How to hand it off in Slack: name the record and ID, post the one query in a code block, say what you want to learn from it (for example "who changed `SBQQ_Terminated_Date__c` and when"), and ask the user to paste the result back. Until then the cause is `UNCONFIRMED: not visible in Snowflake views`.
