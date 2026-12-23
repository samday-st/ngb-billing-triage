-- Invoice_Lines_Enriched
-- Unified NGB + legacy Salesforce Billing invoice lines. Excludes deleted NGB invoices/lines.
-- READ-ONLY. Replace <TENANT_ID> (3 places), <START_DATE>, <END_DATE>. Keep the LIMIT.
-- To look up one invoice instead, change the NGB_Lines_base filter to: inv.INVOICE_NAME = '<INV_NAME>'
WITH
Xref_Product_Group AS (
  SELECT PRODUCT_ID, PRODUCT_CODE, PRODUCT_GROUP
  FROM DSV_WAREHOUSE.DATA_GOVERNANCE.DIM_DQ_NGBM_PRODUCT_GROUPING
),
/* ---------------- NGB: invoice-system fields only ---------------- */
NGB_Lines_base AS (
  SELECT
    'NGB'                                                           AS Inv_Source_System,
    il.ID                                                           AS IL_ID,
    il.ORDER_ITEM_ID                                                AS IL_ORDER_ITEM_ID,
    il.MERCHANT_ID                                                  AS IL_MERCHANT_ID,
    il.REFERENCE_ID                                                 AS IL_REFERENCE_ID,
    il.PRODUCT_NAME                                                 AS IL_PRODUCT_NAME,
    CASE
      WHEN il.CATEGORY IN ('0', '1')                                THEN 'Regular'
      WHEN il.CATEGORY = '2'                                        THEN 'Overage'
      WHEN il.CATEGORY = '3'
           AND DAY(il.START_DATE) = TRY_TO_NUMBER(oo.BLNG_BILLING_DAY_OF_MONTH_C::VARCHAR) THEN 'Regular'
      WHEN il.CATEGORY = '3' AND il.START_DATE = ooi.service_date   THEN 'Regular'
      WHEN il.CATEGORY = '3'                                        THEN 'Manual'
      WHEN il.CATEGORY = '4'                                        THEN 'Shortfall'
      ELSE 'Other'
    END                                                             AS IL_CATEGORY,
    il.CATEGORY                                                     AS IL_RAW_CATEGORY_CODE,
    il.START_DATE::DATE                                             AS IL_START_DATE,
    il.END_DATE::DATE                                               AS IL_END_DATE,
    il.DAYS_USED                                                    AS IL_DAYS_USED,
    CONVERT_TIMEZONE('UTC', 'America/Los_Angeles', il.CREATED_AT)   AS IL_CREATED_AT,
    CONVERT_TIMEZONE('UTC', 'America/Los_Angeles', il.MODIFIED_AT)  AS IL_MODIFIED_AT,
    il.QUANTITY                                                     AS IL_QUANTITY,
    il.UNIT_PRICE / COALESCE(NULLIF(il.PRORATION_FACTOR, 0), 1)     AS IL_UNIT_PRICE,
    il.PRORATED_UNIT_PRICE                                          AS IL_PRORATED_UNIT_PRICE,
    il.PRORATION_FACTOR                                             AS IL_PRORATION_FACTOR,
    il.SUB_TOTAL_AMOUNT                                             AS IL_SUBTOTAL,
    il.NOTES                                                        AS IL_NOTES,
    inv.ID                                                          AS INV_ID,
    inv.INVOICE_NAME                                                AS INV_NAME,
    inv.CONSOLIDATED_INVOICE_NAME                                   AS INV_CONSOLIDATED_INVOICE_NAME,
    inv.SOURCE                                                      AS INV_SOURCE,
    inv.CATEGORY                                                    AS INV_CATEGORY,
    inv.INVOICE_DATE::DATE                                          AS INVOICE_DATE,
    inv.INVOICE_DUE_DATE::DATE                                      AS INVOICE_DUE_DATE,
    inv.SUB_TOTAL_AMOUNT                                            AS INV_SUBTOTAL,
    CONVERT_TIMEZONE('UTC', 'America/Los_Angeles', inv.CREATED_AT)  AS INV_CREATED_AT,
    inv.CREATED_BY                                                  AS INV_CREATED_BY,
    inv.IS_TEST                                                     AS INV_IS_TEST,
    inv.HOLD_TYPE                                                   AS INV_HOLD_TYPE,
    im.STATUS                                                       AS INV_STATUS,
    im.STATE                                                        AS INV_STATE,
    il.PRODUCT_ID                                                   AS PRODUCT_ID,
    il.SUBSCRIPTION_ID                                              AS SUBSCRIPTION_ID,
    COALESCE(nc.ACCOUNT_ID, inv.ACCOUNT_ID)                         AS SoldTo_ACCOUNT_ID,
    inv.ACCOUNT_ID                                                  AS BillTo_ACCOUNT_ID,
    IFF(il.CATEGORY = '3', CONCAT(COALESCE(oi.description, ''), ' ', COALESCE(ord.description, '')), '') AS Manual_Order_Notes,
    ord.order_type_c
  FROM DSV_WAREHOUSE.FINANCE.FACT_NGB_INVOICE_LINE_ITEMS il
  JOIN DSV_WAREHOUSE.FINANCE.FACT_NGB_INVOICES inv
      ON inv.ID = il.INVOICE_ID
  LEFT JOIN DSV_WAREHOUSE.FINANCE.FACT_NGB_INVOICE_METADATA im
      ON im.INVOICE_ID = inv.ID
  LEFT JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_ORDER_ITEM oi
      ON oi.ID = il.ORDER_ITEM_ID
  LEFT JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_ORDER ord
      ON ord.ID = il.ORDER_ID
  LEFT JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_ORDER_ITEM ooi
      ON ooi.ID = oi.original_order_item_id
  LEFT JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_ORDER oo
      ON oo.ID = ooi.ORDER_ID
  LEFT JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_SBQQ_SUBSCRIPTION_C ns
      ON ns.ID = COALESCE(il.SUBSCRIPTION_ID, ooi.SBQQ_SUBSCRIPTION_C)
  LEFT JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_CONTRACT nc
      ON nc.ID = ns.SBQQ_CONTRACT_C
  WHERE inv.TENANT_ID = '<TENANT_ID>' -- Filter early (or filter by inv.INVOICE_NAME = '<INV_NAME>')
),
NGB_Deleted_Lines AS (
  SELECT dl.ID AS IL_ID
  FROM DSV_WAREHOUSE.FINANCE.FACT_NGB_DELETED_INVOICE_LINE_ITEMS dl
  WHERE dl.TENANT_ID = '<TENANT_ID>'
  UNION
  SELECT il.ID
  FROM DSV_WAREHOUSE.FINANCE.FACT_NGB_INVOICE_LINE_ITEMS il
  JOIN DSV_WAREHOUSE.FINANCE.FACT_NGB_DELETED_INVOICES di
    ON di.ID = il.INVOICE_ID
  WHERE di.TENANT_ID = '<TENANT_ID>'
),
NGB_Lines AS (
  SELECT * FROM NGB_Lines_base il
  WHERE NOT EXISTS (SELECT 1 FROM NGB_Deleted_Lines d WHERE d.IL_ID = il.IL_ID)
),
/* ---------------- SF Billing: invoice-system fields only ---------------- */
SF_Lines AS (
  SELECT
    'SF'                                                            AS Inv_Source_System,
    il.ID                                                           AS IL_ID,
    COALESCE(ooi.id, oi.id)                                         AS IL_ORDER_ITEM_ID,
    ooi.merchant_id_c                                               AS IL_MERCHANT_ID,
    NULL::VARCHAR                                                   AS IL_REFERENCE_ID,
    il.CUSTOMER_FACING_NAME_C                                       AS IL_PRODUCT_NAME,
    CASE
      WHEN COALESCE(ord.IS_SYSTEM_AMEND_C, FALSE) = false                                       THEN 'Regular'
      WHEN LOWER(ub.BILL_IMMEDIATELY_C::VARCHAR) = 'false'                                      THEN 'Regular'
      WHEN DAY(il.BLNG_START_DATE_C) = TRY_TO_NUMBER(oo.BLNG_BILLING_DAY_OF_MONTH_C)            THEN 'Regular'
      WHEN il.BLNG_START_DATE_C = ooi.service_date                                              THEN 'Regular'
      WHEN COALESCE(ord.MANUAL_STANDALONE_ORDER_C, FALSE) = true                                THEN 'Manual'
      WHEN LOWER(ub.BILL_IMMEDIATELY_C::VARCHAR) = 'true'                                       THEN 'Incremental'
      ELSE 'Other'
    END                                                             AS IL_CATEGORY,
    NULL::VARCHAR                                                   AS IL_RAW_CATEGORY_CODE,
    il.BLNG_START_DATE_C::DATE                                      AS IL_START_DATE,
    il.BLNG_END_DATE_C::DATE                                        AS IL_END_DATE,
    DATEDIFF(DAY, il.BLNG_START_DATE_C, il.BLNG_END_DATE_C) + 1     AS IL_DAYS_USED,
    CONVERT_TIMEZONE('America/Los_Angeles', il.CREATED_DATE)::TIMESTAMP_NTZ         AS IL_CREATED_AT,
    CONVERT_TIMEZONE('America/Los_Angeles', il.LAST_MODIFIED_DATE)::TIMESTAMP_NTZ   AS IL_MODIFIED_AT,
    il.BLNG_QUANTITY_C                                              AS IL_QUANTITY,
    IFF(il.BLNG_USAGE_SUMMARY_C IS NULL AND il.BLNG_BILLING_TRANSACTION_C IS NULL,
        il.BLNG_UNIT_PRICE_C,
        il.BLNG_UNIT_PRICE_C / COALESCE(NULLIF(il.BLNG_CALCULATED_QUANTITY_C, 0), 1)) AS IL_UNIT_PRICE,
    IFF(il.BLNG_USAGE_SUMMARY_C IS NULL AND il.BLNG_BILLING_TRANSACTION_C IS NULL,
        il.BLNG_UNIT_PRICE_C * il.BLNG_CALCULATED_QUANTITY_C,
        il.BLNG_UNIT_PRICE_C)                                       AS IL_PRORATED_UNIT_PRICE,
    il.BLNG_CALCULATED_QUANTITY_C                                   AS IL_PRORATION_FACTOR,
    il.BLNG_SUBTOTAL_C                                              AS IL_SUBTOTAL,
    il.BLNG_NOTES_C                                                 AS IL_NOTES,
    inv.ID                                                          AS INV_ID,
    inv.NAME                                                        AS INV_NAME,
    NULL::VARCHAR                                                   AS INV_CONSOLIDATED_INVOICE_NAME,
    IFF(ord.MANUAL_STANDALONE_ORDER_C, 'Manual_SF', 'System_SF')    AS INV_SOURCE,
    il.INVOICE_TYPE_C                                               AS INV_CATEGORY,
    inv.BLNG_INVOICE_DATE_C::DATE                                   AS INVOICE_DATE,
    inv.BLNG_DUE_DATE_C::DATE                                       AS INVOICE_DUE_DATE,
    inv.BLNG_SUBTOTAL_C                                             AS INV_SUBTOTAL,
    CONVERT_TIMEZONE('America/Los_Angeles', inv.CREATED_DATE)::TIMESTAMP_NTZ AS INV_CREATED_AT,
    IFF(ord.MANUAL_STANDALONE_ORDER_C = true, ord.created_by_id, '0051P000003nuQGQAY') AS INV_CREATED_BY,
    false::BOOLEAN                                                  AS INV_IS_TEST,
    'NA'                                                            AS INV_HOLD_TYPE,
    inv.BLNG_INVOICE_STATUS_C                                       AS INV_STATUS,
    'NA'::VARCHAR                                                   AS INV_STATE,
    il.BLNG_PRODUCT_C                                               AS PRODUCT_ID,
    COALESCE(ooi.SBQQ_SUBSCRIPTION_C, oi.SBQQ_SUBSCRIPTION_C)       AS SUBSCRIPTION_ID,
    COALESCE(oo.ACCOUNT_ID, ord.ACCOUNT_ID, inv.BLNG_ACCOUNT_C)     AS SoldTo_ACCOUNT_ID,
    inv.BLNG_ACCOUNT_C                                              AS BillTo_ACCOUNT_ID,
    IFF(ord.manual_standalone_order_c, CONCAT(COALESCE(oi.description, ''), ' ', COALESCE(ord.description, '')), '') AS Manual_Order_Notes,
    ord.order_type_c
  FROM DSV_WAREHOUSE.FINANCE.VW_SALESFORCE_BLNG_INVOICE_LINE_C il
  JOIN DSV_WAREHOUSE.FINANCE.VW_SALESFORCE_BLNG_INVOICE_C inv
      ON inv.ID = il.BLNG_INVOICE_C
  JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_ACCOUNT acc_f
      ON acc_f.ID = inv.BLNG_ACCOUNT_C
  LEFT JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_ORDER_ITEM oi
      ON oi.ID = il.ORDER_LINE_RECORD_ID_C
  LEFT JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_ORDER ord
      ON ord.ID = oi.ORDER_ID
  LEFT JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_ORDER_ITEM ooi
      ON ooi.ID = oi.ORIGINAL_ORDER_ITEM_ID
  LEFT JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_USAGE_BATCH_RECORD_C ub
      ON ub.AMENDMENT_BATCH_C = oi.AMENDMENT_BATCH_C
  LEFT JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_ORDER oo
      ON ooi.order_id = oo.id
  WHERE COALESCE(NULLIF(TRIM(acc_f.TENANT_ID_C), ''), acc_f.ID) = '<TENANT_ID>'
    AND COALESCE(il.IS_DELETED, FALSE) = FALSE
    AND COALESCE(il._FIVETRAN_DELETED, FALSE) = FALSE
    AND COALESCE(inv.IS_DELETED, FALSE) = FALSE
    AND COALESCE(inv._FIVETRAN_DELETED, FALSE) = FALSE
),
All_Lines AS (
  SELECT * FROM NGB_Lines
  UNION ALL
  SELECT * FROM SF_Lines
),
Invoice_Lines AS (
  SELECT
    l.*,
    COALESCE(NULLIF(TRIM(a.TENANT_ID_C), ''), a.ID)                 AS TENANT_ID,
    a.id                                                            AS account_id,
    IFF(c.ACCOUNT_ID IS NOT NULL, 'Contract', 'Invoice')            AS ACCOUNT_SOURCE,
    a.NAME                                                          AS ACCOUNT_NAME,
    a.TENANT_NAME_C                                                 AS TENANT_NAME,
    COALESCE(a.CORE_BILLING_SYSTEM_C,
             IFF(oi.billing_enabled_in_sf_c = true, 'Salesforce Billing', 'Other')) AS BILLING_SYSTEM,
    a.NGB_ENABLED_C                                                 AS NGB_ENABLED_ON,
    a.NG_HOLD_ACCOUNT_STATUS_C                                      AS NG_HOLD_ACCOUNT_STATUS,
    a.CUSTOMER_STATUS_PICKLIST_C                                    AS CUSTOMER_STATUS_PICKLIST,
    p.PRODUCT_CODE,
    p.ST_PRODUCT_CODE_C                                             AS ST_PRODUCT_CODE,
    p.NAME                                                          AS PRODUCT_NAME,
    p.ST_CHARGE_TYPE_C                                              AS ST_CHARGE_TYPE,
    COALESCE(NULLIF(TRIM(p.SBQQ_BILLING_TYPE_C), ''), 'Arrears')    AS BILLING_TYPE,
    p.PRODUCT_CATEGORY_C                                            AS PRODUCT_CATEGORY,
    p.PRODUCT_SEGMENT_C                                             AS PRODUCT_SEGMENT,
    COALESCE(xpg.PRODUCT_GROUP, p.PRODUCT_CODE)                     AS PRODUCT_GROUP,
    c.ORDER_BDOM_C                                                  AS BDOM,
    usr.NAME                                                        AS ORDER_CREATED_BY,
    (UPPER(l.INV_STATUS) = 'CANCELLED')                             AS IS_CANCELLED,
    (l.IL_SUBTOTAL = 0)                                             AS IS_ZERO_AMOUNT,
    (COALESCE(p.PRODUCT_CATEGORY_C, 'BLANK')
       IN ('Platform-Payments', 'Platform-Financing', 'Telecom Fees')) AS IS_EXCLUDED_CATEGORY
  FROM All_Lines l
  LEFT JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_SBQQ_SUBSCRIPTION_C s
      ON s.ID = l.SUBSCRIPTION_ID
  LEFT JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_CONTRACT c
      ON c.ID = s.SBQQ_CONTRACT_C
  LEFT JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_ACCOUNT a
      ON a.ID = COALESCE(c.ACCOUNT_ID, l.SoldTo_ACCOUNT_ID)
  LEFT JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_PRODUCT_2 p
      ON p.ID = l.PRODUCT_ID
  LEFT JOIN Xref_Product_Group xpg
      ON xpg.PRODUCT_CODE = p.PRODUCT_CODE
  LEFT JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_ORDER_ITEM oi
      ON oi.ID = l.IL_ORDER_ITEM_ID
  LEFT JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_ORDER ord
      ON ord.ID = oi.order_id
  LEFT JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_USER usr
      ON usr.ID = ord.CREATED_BY_ID
)
SELECT *
FROM Invoice_Lines
WHERE INVOICE_DATE BETWEEN '<START_DATE>' AND '<END_DATE>'
ORDER BY INVOICE_DATE DESC, PRODUCT_GROUP, IL_START_DATE
LIMIT 500;
