-- 0027_mark_lines_printed
--
-- RUNS ON: both
-- WHAT:    mark_lines_printed, which the local server's print worker calls after the printer accepted a ticket.
-- WHY:     Printing (CLAUDE.md section 2): print first, then mark printed, so a failed print (paper out) is never lost.
-- MATCHES: sql/rpc/mark_lines_printed.sql

-- rpc/mark_lines_printed.sql
CREATE FUNCTION public.mark_lines_printed(p_id_business bigint, p_ids bigint[])
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v_n integer;
BEGIN
  PERFORM public.fn_block_on_lockdown(p_id_business);
  UPDATE public.reservation_order SET is_printed = true, updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id = ANY (COALESCE(p_ids, '{}')) AND NOT is_printed;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN pg_catalog.jsonb_build_object('marked', v_n);
END
$$;
ALTER FUNCTION public.mark_lines_printed(bigint, bigint[]) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.mark_lines_printed(bigint, bigint[]) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION public.mark_lines_printed(bigint, bigint[]) TO fasolya_local_server;
