-- 0396_error_flood
--
-- RUNS ON: both
-- WHAT:    ERROR FLOOD RULE: log_system_error keeps at most 20 errors of one customer in an hour, whatever business their calls name,
--          then one CUSTOMER_ERRORS_LIMIT row ('warning'), then none until older ones are an hour old. An index finds a customer's
--          last hour at once. The rows of staff, jobs, sync and shop PCs are never limited.
-- WHY:     Owner, 2026-12-22, from the security review: any customer can make their own calls fail, each was saved for good, most as
--          'critical' with an alert email, so a loop of bad calls buried the real alerts.
-- SAFE:    One index and one function; it keeps its inputs and output and still never refuses its caller. No row changes. On a shop
--          PC no error carries a customer, so nothing changes there; the function is one file on both.
-- MATCHES: sql/rpc/log_system_error.sql, sql/tables/system_error_log.sql
-- TESTS:   sql_test/attack/129_error_flood.sql

-- sql/tables/system_error_log.sql
CREATE INDEX system_error_log_customer_time_idx ON public.system_error_log (id_customer, created_at) WHERE id_customer IS NOT NULL;

-- sql/rpc/log_system_error.sql
CREATE OR REPLACE FUNCTION public.log_system_error(p_id_business bigint, p_source public.error_source, p_code text,
  p_message text, p_details jsonb, p_severity public.error_severity, p_table text DEFAULT NULL,
  p_record_id bigint DEFAULT NULL, p_id_staff bigint DEFAULT NULL, p_id_customer uuid DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_origin  text := COALESCE(NULLIF(pg_catalog.current_setting('app.origin', true), ''), 'cloud');
  v_counter bigint;
  v_hour    bigint;
BEGIN
  -- ERROR FLOOD RULE (0396): the 21st error of one customer in an hour says so, the ones after it are not kept
  IF p_id_customer IS NOT NULL THEN
    PERFORM pg_catalog.pg_advisory_xact_lock(4, pg_catalog.hashtext(p_id_customer::text));
    SELECT COUNT(*) INTO v_hour FROM public.system_error_log
     WHERE id_customer = p_id_customer AND created_at > pg_catalog.now() - interval '1 hour';
    IF v_hour > 20 THEN RETURN; END IF;
    IF v_hour = 20 THEN
      p_code := 'CUSTOMER_ERRORS_LIMIT'; p_severity := 'warning'; p_table := NULL; p_record_id := NULL;
      p_message := 'more than 20 failed calls of this customer in an hour: the rest of the hour is not logged';
      p_details := '{}'::jsonb;
    END IF;
  END IF;
  PERFORM pg_catalog.pg_advisory_xact_lock(2, p_id_business::integer);
  SELECT COALESCE(MAX(counter), 0) + 1 INTO v_counter
    FROM public.system_error_log WHERE origin = v_origin AND id_business = p_id_business;
  INSERT INTO public.system_error_log (origin, id_business, table_name, record_id, id_staff, id_customer,
    error_source, error_code, error_message, error_details, severity, counter)
  VALUES (v_origin, p_id_business, p_table, p_record_id, p_id_staff, p_id_customer,
    p_source, p_code, p_message, COALESCE(p_details, '{}'::jsonb), p_severity, v_counter);
END
$$;
