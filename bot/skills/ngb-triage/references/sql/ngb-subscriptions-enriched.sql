-- NGB_Subscriptions_Enriched
-- Recurring subscriptions, contracts, BDOM and suppressed-tenant flag.
-- Use for all recurring products (ST_CHARGE_TYPE_C != 'One-Time'). NOT for One-Time charges.
-- READ-ONLY. Always replace <TENANT_ID>; keep the LIMIT. Add date bounds on SUB_START / SUB_EFF_END_DATE when the period is known.
-- The SUPPRESSED_USAGE_TENANT list below is a copy. The authoritative list is reference-data/suppressed_tenants.csv
-- (dated snapshot). If the two disagree, trust the snapshot file and say so.
WITH
Xref_Product_Group AS (
  SELECT PRODUCT_ID, PRODUCT_CODE, PRODUCT_GROUP
  FROM DSV_WAREHOUSE.DATA_GOVERNANCE.DIM_DQ_NGBM_PRODUCT_GROUPING
),
NGB_Subscriptions AS (
  SELECT
    -- ===== Subscription =====
    s.ID                                                            AS SUB_ID,
    COALESCE(NULLIF(TRIM(a.TENANT_ID_C), ''), a.ID)                 AS TENANT_ID,
    oo.NAME                                                         AS ORDER_OPPTY_NAME,
    oi.ORDER_TYPE_C                                                 AS OI_ORDER_TYPE,
    p.NAME                                                          AS PRODUCT_NAME,
    c.ORDER_BDOM_C                                                  AS BDOM,
    COALESCE(s.SBQQ_SEGMENT_START_DATE_C, s.SBQQ_START_DATE_C)      AS SUB_START,
    COALESCE(s.SBQQ_SEGMENT_END_DATE_C, s.SBQQ_END_DATE_C)          AS SUB_END,
    s.SBQQ_TERMINATED_DATE_C                                        AS SUB_TERMINATED_DATE,
    COALESCE(s.SBQQ_TERMINATED_DATE_C, s.SBQQ_SEGMENT_END_DATE_C,
             s.SBQQ_END_DATE_C)                                     AS SUB_EFF_END_DATE,
    s.SBQQ_QUANTITY_C                                               AS SUB_QTY,
    IFF(COALESCE(p.product_segment_c, 'NA') = 'Phones Pro'
        AND s.active_pro_c = false, 0,
        s.ORIGINAL_MINIMUM_QUANTITY_C)                              AS SUB_ORG_MIN_QTY,  -- zero for PP with Active_Pro false
    s.FREE_USAGE_QUANTITY_C                                         AS SUB_FREE_QUANTITY,
    s.OVERRIDE_NET_UNIT_C                                           AS SUB_OVERRIDE_NET_UNIT,
    s.SBQQ_BILLING_FREQUENCY_C                                      AS SUB_BILLING_FREQUENCY,
    s.ACTIVE_PRO_C                                                  AS SUB_ACTIVE_PRO,
    s.SBQQ_REVISED_SUBSCRIPTION_C                                   AS SUB_REVISED_SUBSCRIPTION_ID,
    TO_CHAR(DATE_TRUNC('hour', CONVERT_TIMEZONE('America/Los_Angeles', s.CREATED_DATE)),
            'YYYY-MM-DD HH24:00')                                   AS SUB_CREATED_DATE,
    cu.NAME                                                         AS SUB_CREATED_BY,
    s.NAME                                                          AS SUB_NAME,
    -- ===== Tenant / Account =====
    a.ID                                                            AS ACCOUNT_ID,
    a.NAME                                                          AS ACCOUNT_NAME,
    a.TENANT_NAME_C                                                 AS TENANT_NAME,
    a.CORE_BILLING_SYSTEM_C                                         AS CORE_BILLING_SYSTEM,
    a.NGB_ENABLED_C                                                 AS NGB_ENABLED_ON,
    a.NG_HOLD_ACCOUNT_STATUS_C                                      AS NG_HOLD_ACCOUNT_STATUS,
    a.CUSTOMER_STATUS_PICKLIST_C                                    AS CUSTOMER_STATUS_PICKLIST,
    COALESCE(TRIM(a.TENANT_ID_C) IN (
        '859013414','628244180','1045173436','1060287536','888385190','1066422820',
        '880355788','871922871','877202115','4220494872','637862204','937674795',
        '2115156248','885387571','896503213','787932102','946865318','788606918',
        '790083258','1345621411','974513573','1331617574','627550919','1601721252',
        '782451891','849129908','2312237979','835078963','2428822818','1030361641',
        '633758850','2463223061','895745443','2689211670','1622662447','4934572309',
        '4938473109','4939319712','4899031061','4916902933','5014066341','5068874663',
        '5079278613','3912202645','5127375125','5315445530','5296714909','5250138394',
        '5350756894'
    ), FALSE)                                                       AS SUPPRESSED_USAGE_TENANT,
    -- ===== Product (SF) =====
    p.ID                                                            AS PRODUCT_ID,
    p.PRODUCT_CODE,
    p.ST_PRODUCT_CODE_C                                             AS ST_PRODUCT_CODE,
    CASE
        WHEN p.ST_PRODUCT_CODE_C = 'ST_Legacy_13' THEN 'ST_Legacy_0'
        WHEN p.PRODUCT_SEGMENT_C = 'Live Voice'   THEN 'Call'
        WHEN p.PRODUCT_SEGMENT_C = 'Live Chat'    THEN 'Chat'
        ELSE p.ST_PRODUCT_CODE_C
    END                                                             AS USAGE_PRODUCT_CODE,
    CASE
        WHEN COALESCE(p.NBRLY_GROUP_C, FALSE)
          OR p.ST_PRODUCT_CODE_C IN ('ST_FO0001', 'ST_AP0001')      THEN 'Slab'
        WHEN p.ST_PRODUCT_CODE_C = 'ST_Legacy_11'                   THEN 'Block'
        ELSE 'Other'
    END                                                             AS PRICING_MODEL,
    CASE
        WHEN s.BILLING_QTY_C = 'Tenant' AND p.ST_PRODUCT_CODE_C = 'ST_Legacy_13'
            THEN 'Recurring - Usage + Min'
        WHEN p.ST_PRODUCT_CODE_C IN ('ST_FO0001', 'ST_AP0001')
            THEN 'Recurring - Usage + Min'
        ELSE p.ST_CHARGE_TYPE_C
    END                                                             AS ST_CHARGE_TYPE,
    COALESCE(NULLIF(TRIM(p.SBQQ_BILLING_TYPE_C), ''), 'Arrears')    AS BILLING_TYPE,
    p.PRODUCT_CATEGORY_C                                            AS PRODUCT_CATEGORY,
    p.PRODUCT_SEGMENT_C                                             AS PRODUCT_SEGMENT,
    COALESCE(xpg.PRODUCT_GROUP, p.PRODUCT_CODE)                     AS PRODUCT_GROUP,
    p.Tier_Quantity_Minimum_c                                       AS MP_Tier_Min_Qty,
    p.Tier_Quantity_Maximum_c                                       AS MP_Tier_Max_Qty,
    -- ===== Contract =====
    c.ID                                                            AS CON_ID,
    c.IS_MASTER_ORDER_C                                             AS CON_IS_MASTER_ORDER,
    c.WHO_TO_BILL_C                                                 AS CON_WHO_TO_BILL,
    c.ST_MASTER_CONTRACT_C                                          AS CON_ST_MASTER_CONTRACT_ID,
    IFF(c.WHO_TO_BILL_C = 'Parent' AND c.ST_MASTER_CONTRACT_C IS NOT NULL,
        mc.ACCOUNT_ID, c.ACCOUNT_ID)                                AS BILLING_ACCOUNT_ID,
    -- ===== Subscription - Others =====
    s.SBQQ_SEGMENT_START_DATE_c                                     AS SUB_Segment_Start,
    s.SBQQ_SEGMENT_END_DATE_c                                       AS SUB_Segment_End,
    s.exit_ramp_c                                                   AS SUB_Exit_Ramp,
    -- ===== Source Order =====
    o.MASTER_ORDER_C                                                AS ORDER_MASTER_ORDER_ID,
    -- ===== Renewal opportunity =====
    ro.ID                                                           AS RENEWAL_Oppty_ID,
    ro.STAGE_NAME                                                   AS RENEWAL_STAGE,
    ro.DISPOSITION_CODE_C                                           AS RENEWAL_DISPOSITION_CODE,
    ro.CLOSED_LOST_DETAIL_C                                         AS RENEWAL_CLOSED_LOST_DETAIL,
    -- ===== Convenience flags =====
    (COALESCE(s.SBQQ_SEGMENT_START_DATE_C, s.SBQQ_START_DATE_C) <= CURRENT_DATE()
     AND COALESCE(s.SBQQ_TERMINATED_DATE_C, s.SBQQ_SEGMENT_END_DATE_C,
                  s.SBQQ_END_DATE_C) >= CURRENT_DATE())             AS IS_ACTIVE_TODAY,
    (COALESCE(s.SBQQ_SEGMENT_START_DATE_C, s.SBQQ_START_DATE_C)
       < COALESCE(s.SBQQ_TERMINATED_DATE_C, s.SBQQ_SEGMENT_END_DATE_C,
                  s.SBQQ_END_DATE_C))                               AS IS_START_LT_END,
    COALESCE(a.CORE_BILLING_SYSTEM_C,
             IFF(s.billing_in_sf_and_ngb_c = true,
             'Salesforce Billing', 'Other'))                        AS Billing_System,
    NOT (COALESCE(p.ST_PRODUCT_CODE_C, 'BLANK') = 'ST_Product_11'
         AND COALESCE(s.ACTIVE_PRO_C, FALSE) = FALSE)               AS IS_MP_ACTIVE_OR_NON_MP,
    (COALESCE(p.PRODUCT_CATEGORY_C, 'BLANK')
       IN ('Project Tracking', 'IBS / Glass Doctor', 'Platform-Payments',
           'Platform-Financing', 'Telecom Fees'))                   AS IS_EXCLUDED_PRODUCT,
    IFF(COALESCE(p.PRODUCT_CATEGORY_C, 'BLANK') IN ('Core_Roofing', 'Core_Construction')
        AND COALESCE(c.MULTI_TENANT_DEAL_C, FALSE) = TRUE,
        COALESCE(c.IS_CHILD_CONTRACT_C, FALSE) = FALSE,
        ((COALESCE(c.MULTI_TENANT_DEAL_C, FALSE) = TRUE AND COALESCE(c.IS_CHILD_CONTRACT_C, FALSE) = TRUE)
         OR COALESCE(c.MULTI_TENANT_DEAL_C, FALSE) = FALSE))        AS IS_BILLABLE_SUB
  FROM DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_SBQQ_SUBSCRIPTION_C s
  JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_CONTRACT c
      ON c.ID = s.SBQQ_CONTRACT_C
  LEFT JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_CONTRACT mc
      ON mc.ID = c.ST_MASTER_CONTRACT_C
  JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_ACCOUNT a
      ON a.ID = c.ACCOUNT_ID
  JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_PRODUCT_2 p
      ON p.ID = s.SBQQ_PRODUCT_ID_C
  LEFT JOIN Xref_Product_Group xpg
      ON xpg.PRODUCT_CODE = p.PRODUCT_CODE
  LEFT JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_USER cu
      ON cu.ID = s.CREATED_BY_ID
  LEFT JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_OPPORTUNITY ro
      ON ro.ID = c.SBQQ_RENEWAL_OPPORTUNITY_C
  LEFT JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_ORDER_ITEM oi
      ON oi.ID = s.SBQQ_ORDER_PRODUCT_C
  LEFT JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_ORDER o
      ON o.ID = oi.ORDER_ID
  LEFT JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_OPPORTUNITY oo
      ON oo.ID = o.OPPORTUNITY_ID
  WHERE COALESCE(p.ST_CHARGE_TYPE_C, 'BLANK') != 'One-Time'
    AND COALESCE(NULLIF(TRIM(a.TENANT_ID_C), ''), a.ID) = '<TENANT_ID>' -- Replace <TENANT_ID> (or filter by ACCOUNT_ID)
)
SELECT *
FROM NGB_Subscriptions
WHERE IS_BILLABLE_SUB = true
ORDER BY account_id, product_group, sub_start, SUB_EFF_END_DATE, SUB_CREATED_DATE
LIMIT 500;
