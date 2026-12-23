-- Fintech_Duplicate_Order
-- Active Fintech order items where the same tenant + product + merchant (+ portal username for ST_Product_3-10)
-- appears on more than one Activated order. READ-ONLY. Report only; never recommend void or credit.
-- To scope to one tenant, add  AND a.TENANT_ID_C = '<TENANT_ID>'  to the WHERE clause of CTE "items".
-- ST_Product_1 (MRP Service Fee) covers ST_Product_2; ST_Product_3 (Profitstars Service Fee) covers ST_Product_4-10.
WITH service_fee_merchant AS (
    SELECT
        oi.ORDER_ID,
        MAX(IFF(p.ST_PRODUCT_CODE_C = 'ST_Product_1', oi.MERCHANT_ID_C, NULL)) AS MRP_FEE_MERCHANT_ID,
        MAX(IFF(p.ST_PRODUCT_CODE_C = 'ST_Product_3', oi.MERCHANT_ID_C, NULL)) AS PS_FEE_MERCHANT_ID
    FROM DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_ORDER_ITEM oi
    JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_PRODUCT_2 p
        ON oi.PRODUCT_2_ID = p.ID
    WHERE p.ST_PRODUCT_CODE_C IN ('ST_Product_1', 'ST_Product_3')
        AND oi.MERCHANT_ID_C IS NOT NULL
    GROUP BY oi.ORDER_ID
),
items AS (
    SELECT
        oi.*,
        p.ST_PRODUCT_CODE_C,
        p.NAME AS PRODUCT_NAME,
        o.ORDER_NUMBER,
        o.STATUS AS ORDER_STATUS,
        o.ACCOUNT_ID,
        o.ONBOARDING_C AS ORDER_ONBOARDING_ID,
        a.TENANT_ID_C,
        -- Merchant missing on the product -> take it from the Service Fee line on the same order
        COALESCE(
            oi.MERCHANT_ID_C,
            CASE
                WHEN p.ST_PRODUCT_CODE_C = 'ST_Product_2' THEN sf.MRP_FEE_MERCHANT_ID
                WHEN p.ST_PRODUCT_CODE_C IN ('ST_Product_4', 'ST_Product_5', 'ST_Product_6', 'ST_Product_7', 'ST_Product_8', 'ST_Product_9', 'ST_Product_10')
                    THEN sf.PS_FEE_MERCHANT_ID
            END
        ) AS EFFECTIVE_MERCHANT_ID,
        CASE
            WHEN oi.MERCHANT_ID_C IS NOT NULL THEN 'Order Item'
            WHEN sf.ORDER_ID IS NOT NULL
                 AND COALESCE(IFF(p.ST_PRODUCT_CODE_C = 'ST_Product_2', sf.MRP_FEE_MERCHANT_ID, sf.PS_FEE_MERCHANT_ID), '') <> ''
                THEN 'Service Fee (same order)'
            ELSE 'Missing'
        END AS MERCHANT_ID_SOURCE
    FROM DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_ORDER_ITEM oi
    JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_ORDER o
        ON oi.ORDER_ID = o.ID
    JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_ACCOUNT a
        ON o.ACCOUNT_ID = a.ID
    JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_PRODUCT_2 p
        ON oi.PRODUCT_2_ID = p.ID
    LEFT JOIN service_fee_merchant sf
        ON sf.ORDER_ID = oi.ORDER_ID
    WHERE p.ST_PRODUCT_CODE_C IN ('ST_Product_1', 'ST_Product_2', 'ST_Product_3', 'ST_Product_4', 'ST_Product_5', 'ST_Product_6', 'ST_Product_7', 'ST_Product_8', 'ST_Product_9', 'ST_Product_10')
        AND oi.IS_SYSTEM_AMENDMENT_C = FALSE
        AND oi.END_DATE > CURRENT_DATE
        AND (oi.SBQQ_TERMINATED_DATE_C IS NULL OR oi.SBQQ_TERMINATED_DATE_C > CURRENT_DATE)
        AND (a.CORE_BILLING_SYSTEM_C = 'NextGen Billing' OR oi.BILLING_ENABLED_IN_SF_C = TRUE)
        AND o.STATUS = 'Activated'
),
base AS (
    SELECT
        i.ID,
        i.TENANT_ID_C               AS "Order.Account.Tenant_ID__c",
        i.ST_PRODUCT_CODE_C         AS "Product2.ST_ProductCode__c",
        i.MERCHANT_ID_C,
        i.EFFECTIVE_MERCHANT_ID,
        i.MERCHANT_ID_SOURCE,
        i.PRODUCT_NAME              AS "Product2.Name",
        i.ORDER_ID,
        i.ORDER_NUMBER              AS "Order.OrderNumber",
        i.ORDER_STATUS              AS "Order.Status",
        i.SERVICE_DATE,
        i.END_DATE,
        i.QUANTITY,
        i.SBQQ_TERMINATED_DATE_C,
        i.OVERRIDE_NET_UNIT_C,
        i.BLNG_HOLD_BILLING_C,
        i.BLNG_INVOICE_RUN_C,
        i.BLNG_INVOICE_RUN_START_DATE_C,
        i.BLNG_INVOICE_RUN_PROCESSING_STATUS_C,
        i.BLNG_INVOICE_RUN_STATUS_INDEX_C,
        c.ID                        AS CONTRACT_ID,
        c.CONTRACT_NUMBER,
        s.ID                        AS SUBSCRIPTION_ID,
        s.NAME                      AS SUBSCRIPTION_NAME,
        s.SBQQ_SUBSCRIPTION_START_DATE_C AS "SBQQ__SubscriptionStartDate__c",
        s.SBQQ_START_DATE_C             AS "SBQQ__StartDate__c",
        s.OVERRIDE_NET_UNIT_C           AS "Subscription.Override_Net_Unit__c",
        ob.NAME                         AS "Onboarding.Name",
        ob.MERCHANT_ID_C                AS "Onboarding.Merchant_ID__c",
        ob.PORTAL_USERNAME_C            AS "Onboarding.Portal_Username__c",
        -- Duplicate key: ST_Product_1/2 = Tenant|Product|Merchant; ST_Product_3-10 adds Portal Username
        CASE
            WHEN i.ST_PRODUCT_CODE_C IN ('ST_Product_1', 'ST_Product_2')
                THEN CONCAT_WS('|', i.TENANT_ID_C, i.ST_PRODUCT_CODE_C, COALESCE(i.EFFECTIVE_MERCHANT_ID, ''))
            ELSE CONCAT_WS('|', i.TENANT_ID_C, i.ST_PRODUCT_CODE_C, COALESCE(i.EFFECTIVE_MERCHANT_ID, ''), COALESCE(ob.PORTAL_USERNAME_C, ''))
        END                             AS DUP_KEY
    FROM items i
    LEFT JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_CONTRACT c
        ON c.SBQQ_ORDER_C = i.ORDER_ID
    LEFT JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_SBQQ_SUBSCRIPTION_C s
        ON s.SBQQ_ORDER_PRODUCT_C = i.ID
        AND s.SBQQ_CONTRACT_C = c.ID
    -- Use the onboarding record linked to the order item (fallback: the order). Joining on
    -- account + merchant matched every OB for the merchant and created false duplicates.
    LEFT JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_ONBOARDING_C ob
        ON ob.ID = COALESCE(i.ONBOARDING_C, i.ORDER_ONBOARDING_ID)
)
SELECT
    *,
    COUNT(DISTINCT ORDER_ID) OVER (PARTITION BY DUP_KEY) AS DUP_ORDER_COUNT
FROM base
QUALIFY COUNT(DISTINCT ORDER_ID) OVER (PARTITION BY DUP_KEY) > 1
ORDER BY "Order.Account.Tenant_ID__c", "Product2.ST_ProductCode__c", EFFECTIVE_MERCHANT_ID, "Order.OrderNumber" DESC;
