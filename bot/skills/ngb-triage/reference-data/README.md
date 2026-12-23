# Reference data snapshot

**Snapshot date: 2026-12-20.** Exported read-only from the NGB master reference Google Sheet (ID `11DCNdPrfKySGZY-LVIQ4ySMtQzzNRrFmxj5P8XGtIdU`). This is a copy: later edits to the Sheet are not reflected here. If a user says a product, obsolete flag, suppressed tenant, supersede mapping or churn mapping was changed after the snapshot date, say the snapshot may be behind and ask them to confirm.

| File | Sheet tab | Rows | Use |
|---|---|---|---|
| `product_grouping.csv` | Product Grouping | about 420 | Resolve product short forms, names and codes. **Large: search with `grep -i`, never open it whole.** Columns: ProductCode, Product_Group, Short Form, Also called as, Name, ST_ProductCode__c, Product_Segment__c, Product_Category__c, Grouping__c, ST_Charge_Type__c, SBQQ__ChargeType__c, Status, Question |
| `obsolete_products.csv` | Obsolete Products | 5 | Obsolete product check |
| `suppressed_tenants.csv` | Suppressed Tenants | 49 | Tenants whose usage billing is suppressed (Contract Minimum only). Matches the list hard-coded in `references/sql/ngb-subscriptions-enriched.sql` at snapshot time. |
| `superceeded_product_mapping.csv` | Superceeded Product Mapping | 12 | Bundle supersede map (spelling is as in the source) |
| `non_supported_products.csv` | Non-Supported Products | 46 | Product codes NGB does not support (UNCONFIRMED; verify before relying on it) |
| `churn_case_product_type_mapping.csv` | Churn Case Product_Type mapping | 22 | Maps churn case product type to category or segment |
| `fintech_product.csv` | Fintech Product | 10 | MRP and Profitstars codes and names (`ST_Product_1` to `10`) |

Lookup examples:
```bash
grep -i 'sp' product_grouping.csv | head -20        # short form or name search
grep -c '^' product_grouping.csv                      # row count
grep -x '123456789' suppressed_tenants.csv            # is a tenant suppressed? (check the file's header/column first)
```
