-- log_system_error(p_id_business bigint, p_source public.error_source, p_code text, p_message text,
--                  p_details jsonb, p_severity public.error_severity, p_table text DEFAULT NULL,
--                  p_record_id bigint DEFAULT NULL, p_id_staff bigint DEFAULT NULL,
--                  p_id_customer uuid DEFAULT NULL) RETURNS void
--
-- RUNS ON:   both
-- PURPOSE:   Writes one row of the developer's error log, numbered 1, 2, 3 … per (origin,
--            business) with no gaps (system_error_log.counter). Called by the server AFTER a
--            failed action was undone, in a new transaction (WHO LOGS A FAILED ACTION), or inside
--            a job whose transaction commits (a reconciliation correction).
-- INPUTS:    the business (0 = none), the source, the code (DETAIL code or SQLSTATE), the message,
--            the details (never passwords, tokens, chat text, phones or addresses), the severity,
--            and the row and actor the error names.
-- OUTPUT:    nothing.
-- TABLES:    system_error_log (read the last counter, insert)
-- LOCKS:     advisory lock (2, id_business) for the counter (LOCK NAMES), so two errors at the same
--            moment never get the same number.
-- CHECKS:    none (it must never refuse a log row).
-- CALLED BY: the local server and the cloud API after a failed call; cron jobs; reconciliations;
--            the sync worker.
-- ACCESS:    internal, never granted to logins (a login could flood the log with fake alerts).
--            The servers call it with their own roles: on the local database the local server program's
--            role fasolya_local_server (0155, local only: on the cloud that role is a shop PC's login).
--            SECURITY DEFINER (0154): it writes the log with its owner's rights, so no caller needs a right
--            on system_error_log. SET search_path = ''.
-- ERRORS:    none of its own.

CREATE FUNCTION public.log_system_error(p_id_business bigint, p_source public.error_source, p_code text,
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
BEGIN
  PERFORM pg_catalog.pg_advisory_xact_lock(2, p_id_business::integer);
  SELECT COALESCE(MAX(counter), 0) + 1 INTO v_counter
    FROM public.system_error_log WHERE origin = v_origin AND id_business = p_id_business;
  INSERT INTO public.system_error_log (origin, id_business, table_name, record_id, id_staff, id_customer,
    error_source, error_code, error_message, error_details, severity, counter)
  VALUES (v_origin, p_id_business, p_table, p_record_id, p_id_staff, p_id_customer,
    p_source, p_code, p_message, COALESCE(p_details, '{}'::jsonb), p_severity, v_counter);
END
$$;
ALTER FUNCTION public.log_system_error(bigint, public.error_source, text, text, jsonb, public.error_severity, text, bigint, bigint, uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.log_system_error(bigint, public.error_source, text, text, jsonb, public.error_severity, text, bigint, bigint, uuid) FROM PUBLIC;
