-- Fintech_Price_Comparison
-- Compare ServiceTitan portal config price (MRP + Profitstars) vs Salesforce active order price.
-- Join key: Tenant ID + Product Name. READ-ONLY.
-- Scope it to one tenant before running: add  AND _tenant_id::varchar = '<TENANT_ID>'  to cte_namedvalue,
-- and  AND a.TENANT_ID_C::varchar = '<TENANT_ID>'  to cte_sf. Never run it unfiltered for a tenant question.
-- NOTE: the NextGen Billing filter in cte_sf is commented out in the source query (UNCONFIRMED whether intended).
WITH
cte_namedvalue AS (
    SELECT _tenant_id::varchar AS tenant_id, _tenant_name AS tenant_name, try_parse_json(value) AS value
    FROM TENANT_DATA.DBO.NAMEDVALUE
    WHERE name = 'Configuration'
),
cte_st AS (
    SELECT  nv.tenant_id, nv.tenant_name,
            TRIM(CONCAT(prod.value:"Name", ' ', prod_items.value:"Name"), ' \n\r\t') AS product,
            ffprd.value:"Fee"::number(18,4) AS st_price,
            ffprd.value:"MinimumNumToCharge"::varchar AS st_quantity,
            ffprd.value:"EffectiveDate"::date AS st_effective_from
    FROM cte_namedvalue nv
        , lateral flatten(input => nv.value:"Billing":"Products", outer => true) prod
        , lateral flatten(input => prod.value:"ProductItems", outer => true) prod_items
        , lateral flatten(input => prod_items.value:"FlatFeePeriods", outer => true) ffprd
    WHERE prod.value:"Name" IN ('Membership Renewal Protection', 'Profitstars')
      AND prod.value:"Active" = true
    QUALIFY DENSE_RANK() OVER (PARTITION BY nv.tenant_id, product ORDER BY st_effective_from DESC) = 1
),
cte_sf AS (
    SELECT  a.TENANT_ID_C::varchar  AS tenant_id,
            a.ID                    AS account_id,
            a.CORE_BILLING_SYSTEM_C AS core_billing_system,
            a.BILLING_ENABLED_C     AS account_billing_enabled,
            a.BILLING_DISABLED_C    AS account_billing_disabled,
            p.NAME                  AS product,
            p.ST_PRODUCT_CODE_C     AS st_product_code,
            oi.ID                   AS order_item_id,
            s.ID                    AS subscription_id,
            s.OVERRIDE_NET_UNIT_C   AS sub_override_net_unit,
            o.ID                    AS order_id,
            o.ORDER_NUMBER,
            oi.MERCHANT_ID_C,
            oi.UNIT_PRICE           AS sf_unit_price,
            oi.OVERRIDE_NET_UNIT_C  AS sf_override_net_unit,
            COALESCE(oi.OVERRIDE_NET_UNIT_C, oi.UNIT_PRICE)::number(18,4) AS sf_price,
            oi.QUANTITY             AS sf_quantity,
            oi.SERVICE_DATE, oi.END_DATE
    FROM DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_ORDER_ITEM oi
    JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_ORDER o      ON oi.ORDER_ID = o.ID
    JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_ACCOUNT a    ON o.ACCOUNT_ID = a.ID
    JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_PRODUCT_2 p  ON oi.PRODUCT_2_ID = p.ID
    LEFT JOIN DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_SBQQ_SUBSCRIPTION_C s ON s.SBQQ_ORDER_PRODUCT_C = oi.ID
    WHERE p.ST_PRODUCT_CODE_C IN ('ST_Product_1','ST_Product_2','ST_Product_3','ST_Product_4','ST_Product_5',
                                  'ST_Product_6','ST_Product_7','ST_Product_8','ST_Product_9','ST_Product_10')
      AND oi.IS_SYSTEM_AMENDMENT_C = FALSE
      AND oi.END_DATE > CURRENT_DATE
      AND (oi.SBQQ_TERMINATED_DATE_C IS NULL OR oi.SBQQ_TERMINATED_DATE_C > CURRENT_DATE)
     -- AND (a.CORE_BILLING_SYSTEM_C = 'NextGen Billing' OR oi.BILLING_ENABLED_IN_SF_C = TRUE)
      AND o.STATUS = 'Activated'
)
SELECT  COALESCE(st.tenant_id, sf.tenant_id)      AS tenant_id,
        st.tenant_name,
        sf.account_id,
        sf.core_billing_system,
        sf.account_billing_enabled,
        sf.account_billing_disabled,
        COALESCE(st.product, sf.product)          AS product,
        COALESCE(st.tenant_id, sf.tenant_id) || ' - ' || COALESCE(st.product, sf.product) AS tenant_product_key,
        st.st_price, sf.sf_price,
        sf.sf_price - st.st_price                 AS price_diff,
        CASE
            WHEN st.tenant_id IS NULL THEN 'Missing in ST'
            WHEN sf.tenant_id IS NULL THEN 'Missing in SF'
            WHEN st.st_price = sf.sf_price THEN 'Match'
            ELSE 'Price Mismatch'
        END                                       AS compare_status,
        st.st_quantity, sf.sf_quantity, st.st_effective_from,
        sf.sf_unit_price, sf.sf_override_net_unit,
        sf.st_product_code, sf.order_id, sf.order_number, sf.order_item_id, sf.subscription_id, sf.sub_override_net_unit, sf.merchant_id_c, sf.service_date, sf.end_date
FROM cte_st st
FULL OUTER JOIN cte_sf sf
    ON st.tenant_id = sf.tenant_id
   AND st.product   = sf.product
ORDER BY compare_status, tenant_id, product;
