-- fn_business_has_records(p_id_business bigint) RETURNS boolean
--
-- RUNS ON:   both
-- PURPOSE:   True once a business holds anything beyond what sign-up created (the old base
--            currency lock, replaced by the BASE CURRENCY CHANGE RULE): a second staff row, a second currency or drawer row, or any row of any other
--            table with an id_business column. The table list is read from the catalog, so a table
--            added later is covered without editing this function. Left out: what sign-up makes
--            (business_invoice_counter, business_sync) and the servers' own records
--            (daily_job_run, system_error_log, request_key, sync_queue).
-- INPUTS:    p_id_business
-- OUTPUT:    true when the base currency may no longer be edited.
-- TABLES:    every public table with an id_business column (read, LIMIT 1 each)
-- LOCKS:     none itself; its callers hold the business row FOR UPDATE (BASE CURRENCY LOCK).
-- CHECKS:    none
-- CALLED BY: nothing since 2026-11-22: the BASE CURRENCY CHANGE RULE now locks the base only on
--            money rows (migration 0011). Kept, because schema changes are additive only.
-- ACCESS:    internal. SET search_path = ''.
-- ERRORS:    none.

CREATE FUNCTION public.fn_business_has_records(p_id_business bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  t text;
  v_found boolean;
BEGIN
  IF (SELECT pg_catalog.count(*) FROM public.staff WHERE id_business = p_id_business) > 1
     OR (SELECT pg_catalog.count(*) FROM public.currency WHERE id_business = p_id_business) > 1
     OR (SELECT pg_catalog.count(*) FROM public.business_summary WHERE id_business = p_id_business) > 1 THEN
    RETURN true;
  END IF;
  FOR t IN
    SELECT c.table_name::text FROM information_schema.columns c
      JOIN information_schema.tables tb ON tb.table_schema = c.table_schema AND tb.table_name = c.table_name
     WHERE c.table_schema = 'public' AND c.column_name = 'id_business' AND tb.table_type = 'BASE TABLE'
       AND c.table_name NOT IN ('staff', 'currency', 'business_summary', 'business_invoice_counter',
                                'business_sync', 'daily_job_run', 'system_error_log', 'request_key', 'sync_queue')
  LOOP
    EXECUTE pg_catalog.format('SELECT EXISTS (SELECT 1 FROM public.%I WHERE id_business = $1)', t)
      INTO v_found USING p_id_business;
    IF v_found THEN
      RETURN true;
    END IF;
  END LOOP;
  RETURN false;
END
$$;

ALTER FUNCTION public.fn_business_has_records(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_business_has_records(bigint) FROM PUBLIC;
