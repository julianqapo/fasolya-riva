-- carry_on_system_errors(p_id_business bigint, p_last_id bigint, p_last_counter bigint) RETURNS integer
--
-- RUNS ON:   local only
-- PURPOSE:   SYSTEM ERROR LOG SYNC RULE, THE NUMBERS CARRY ON: this shop PC is new or was emptied, so it numbered its error
--            rows from 1, and the cloud holds the PC before it under those numbers. The rows not yet sent are numbered after
--            the cloud's highest, in the order they happened and with no gap, and so is every later one.
--            Example: the cloud holds 300 errors of Riva's old PC; the new PC's errors 1 and 2 become 301 and 302, the next is 303.
-- INPUTS:    the business (the shop PC's own); the highest id and counter the cloud holds (push_system_errors: "last")
-- OUTPUT:    how many rows were numbered again
-- TABLES:    system_error_log (update: id, counter of rows not sent), its id counter
-- LOCKS:     advisory locks (2, business) and (2, 0), as log_system_error takes: no row gets a number meanwhile
-- CHECKS:    both numbers 1 or more (INVALID_VALUE); only this business's rows written on this PC and not sent yet
-- CALLED BY: the local server's log worker (shop-pc/server/src/cloud/logs.ts), its own role
-- ACCESS:    SECURITY DEFINER, granted only to fasolya_local_server, never to logins. SET search_path = ''.
-- ERRORS:    INVALID_VALUE

CREATE FUNCTION public.carry_on_system_errors(p_id_business bigint, p_last_id bigint, p_last_counter bigint)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_n integer; v_far_id bigint; v_far_counter bigint;
BEGIN
  IF p_last_id IS NULL OR p_last_id < 1 OR p_last_counter IS NULL OR p_last_counter < 1 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the highest numbers the cloud holds', 'system_error_log', NULL);
  END IF;
  PERFORM pg_catalog.pg_advisory_xact_lock(2, p_id_business::integer);
  PERFORM pg_catalog.pg_advisory_xact_lock(2, 0);
  SELECT p_last_id + COALESCE(pg_catalog.max(id), 0), p_last_counter + COALESCE(pg_catalog.max(counter), 0) INTO v_far_id, v_far_counter
    FROM public.system_error_log WHERE id_business = p_id_business AND origin = 'local';
  -- first out of the way, past every old and new number, so no row ever takes a number another still has
  UPDATE public.system_error_log SET id = id + v_far_id, counter = counter + v_far_counter
   WHERE id_business = p_id_business AND origin = 'local' AND NOT is_synced;
  UPDATE public.system_error_log e SET id = p_last_id + n.rn, counter = p_last_counter + n.rn
    FROM (SELECT id, pg_catalog.row_number() OVER (ORDER BY counter) AS rn FROM public.system_error_log
           WHERE id_business = p_id_business AND origin = 'local' AND NOT is_synced) n
   WHERE e.id_business = p_id_business AND e.origin = 'local' AND e.id = n.id;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  PERFORM pg_catalog.setval('public.system_error_log_id_seq', GREATEST(s.last_value, p_last_id + v_n)) FROM public.system_error_log_id_seq s;
  RETURN v_n;
END
$$;
ALTER FUNCTION public.carry_on_system_errors(bigint, bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.carry_on_system_errors(bigint, bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.carry_on_system_errors(bigint, bigint, bigint) TO fasolya_local_server;
