-- 0203_carry_on_system_errors
--
-- RUNS ON: local
-- WHAT:    carry_on_system_errors: the shop PC numbers its error rows not yet sent after the highest the cloud holds, and goes
--          on from there.
-- WHY:     Its errors start from 1 on a new or emptied PC, where the cloud holds the PC before it (0202). Example: the cloud
--          holds 300 errors of Riva's old PC; the new PC's first two become 301 and 302.
-- MATCHES: sql/rpc/carry_on_system_errors.sql; sql/RULES.md SYSTEM ERROR LOG SYNC RULE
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
