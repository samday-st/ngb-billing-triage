-- ST_Usage_Enriched
-- Daily usage batches for non-Call/Chat products, with BILL_IMMEDIATELY_C deduplication.
-- READ-ONLY. Replace <TENANT_ID>, <START_DATE>, <END_DATE> with the billing window under investigation.
-- Schedule Engine Call/Chat usage is NOT here: it lives in SCHEDULE_ENGINE_EXT.SE_BILLING.LIVE_CALLS_AND_CHATS_V2
-- (key name_key = ONBOARDING_C.CLIENT_KEY_C; chat = COUNT(*) where is_billable; voice = SUM(billable_units)/2).
WITH rec AS (
  SELECT
    r.TENANT_ID_C,
    r.PRODUCT_CODE_C AS ST_PRODUCT_CODE,
    r.USAGE_START_DATE_C,
    r.USAGE_END_DATE_C,
    r.QUANTITY_C,
    r.BILL_IMMEDIATELY_C,
    CONVERT_TIMEZONE('America/Los_Angeles', r.CREATED_DATE)::DATE AS CREATED_DATE_PT,
    r.ID,
    r.MESSAGE_C,
    r.STATUS_C,
    r.AMENDMENT_BATCH_C
  FROM DSV_WAREHOUSE.PUBLIC.VW_SALESFORCE_USAGE_BATCH_RECORD_C r
  WHERE r.TENANT_ID_C = '<TENANT_ID>'
    AND r.USAGE_START_DATE_C BETWEEN '<START_DATE>' AND '<END_DATE>'
    AND COALESCE(r.PRODUCT_CODE_C, '') NOT IN ('Call', 'Chat')
  QUALIFY (
      COALESCE(r.BILL_IMMEDIATELY_C, FALSE) = TRUE
      OR ROW_NUMBER() OVER (
           PARTITION BY r.TENANT_ID_C, r.USAGE_START_DATE_C, r.PRODUCT_CODE_C,
                        COALESCE(r.BILL_IMMEDIATELY_C, FALSE)
           ORDER BY r.CREATED_DATE, r.ID
         ) = 1
  )
)
SELECT *
FROM rec
ORDER BY ST_PRODUCT_CODE, USAGE_START_DATE_C DESC
LIMIT 1000;
