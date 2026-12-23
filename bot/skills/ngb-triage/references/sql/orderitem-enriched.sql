-- OrderItem_Enriched
-- One-time charges (ST_CHARGE_TYPE_C = 'One-Time'). Includes Draft orders: do NOT exclude Order.STATUS = 'Draft'.
-- READ-ONLY. Replace <TENANT_ID>. Keep the LIMIT.
WITH OneTime_Order_Items AS (
  SELECT
    COALESCE(NULLIF(TRIM(a.TENANT_ID_C), ''), a.ID)                 AS TENANT_ID,
    a.ID                                                            AS ACCOUNT_ID,
    a.NAME                                                          AS ACCOUNT_NAME,
    IFF(CONVERT_TIMEZONE('America/Los_Angeles', oi.CREATED_DATE)::DATE > a.NGB_ENABLED_C::DATE,
        'NGB', 'SF')                                                AS BILLING_SYSTEM,
    o.STATUS                                                        AS ORDER_STATUS,
    o.ORDER_NUMBER,
    oi.ID                                                           AS ORDER_ITEM_ID,
    p.PRODUCT_CODE,
    p.ST_PRODUCT_CODE_C                                             AS ST_PRODUCT_CODE,
    p.NAME                                                          AS PRODUCT_NAME,
    a.NGB_ENABLED_C                                                 AS NGB_ENABLED_ON,
    oi.SERVICE_DATE,
    CONVERT_TIMEZONE('America/Los_Angeles', o.ACTIVATED_DATE)::TIMESTAMP_NTZ AS ACTIVATED_DATE_PST,
    CONVERT_TIMEZONE('America/Los_Angeles', oi.CREATED_DATE)::TIMESTAMP_NTZ  AS OI_CREATED_DATE_PST,
    oi.blng_hold_billing_c                                          AS Hold_Billing,
    ROUND(oi.UNIT_PRICE * oi.QUANTITY, 2)::NUMBER(18,2)             AS EXPECTED_AMOUNT,
    COALESCE(o.MANUAL_STANDALONE_ORDER_C, FALSE)                    AS Is_MANUAL_ORDER,
    CASE
      WHEN COALESCE(oi.IS_SYSTEM_AMENDMENT_C, FALSE) = TRUE
        THEN COALESCE(o.MANUAL_STANDALONE_ORDER_C, FALSE)
      WHEN o.MULTI_TENANT_DEAL_C = TRUE
       AND COALESCE(o.IS_MASTER_ORDER_C, FALSE) = FALSE
       AND mo.WHO_TO_BILL_NRR_C = 'Parent'                          THEN FALSE
      WHEN o.MULTI_TENANT_DEAL_C = TRUE
       AND o.IS_MASTER_ORDER_C = TRUE
       AND o.WHO_TO_BILL_NRR_C = 'Parent'                           THEN TRUE
      WHEN o.IS_MASTER_ORDER_C = TRUE                               THEN FALSE
      ELSE TRUE
    END                                                             AS IS_BILLABLE,
    usr.NAME                                                        AS OI_CREATED_BY,
    o.multi_tenant_deal_c,
    o.is_master_order_c,
    a.test_account_c                                                AS is_test_account
  FROM DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_ORDER_ITEM oi
  JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_ORDER o
    ON o.ID = oi.ORDER_ID
  LEFT JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_ORDER mo
    ON mo.ID = o.MASTER_ORDER_C
  JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_ACCOUNT a
    ON a.ID = o.ACCOUNT_ID
  JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_PRODUCT_2 p
    ON p.ID = oi.PRODUCT_2_ID
   AND p.ST_CHARGE_TYPE_C = 'One-Time'
  LEFT JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_USER usr
    ON usr.ID = oi.CREATED_BY_ID
  WHERE COALESCE(NULLIF(TRIM(a.TENANT_ID_C), ''), a.ID) = '<TENANT_ID>'
    AND a.CORE_BILLING_SYSTEM_C = 'NextGen Billing'
    AND COALESCE(oi.UNIT_PRICE * oi.QUANTITY, 0) <> 0
)
SELECT *
FROM OneTime_Order_Items
ORDER BY OI_CREATED_DATE_PST DESC
LIMIT 500;
