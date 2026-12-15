-- mark_lines_printed(p_id_business bigint, p_ids bigint[]) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Printing (CLAUDE.md section 2): AFTER the printer accepted a ticket, marks those parent lines printed. Print first, mark
--            second, so a failed print is never lost. Marking a line already printed changes nothing.
-- INPUTS:    the business; the parent lines the printer accepted
-- OUTPUT:    {"marked": number of lines}
-- TABLES:    reservation_order (update)
-- LOCKS:     the business lock (fn_block_on_lockdown); the lines (one UPDATE)
-- CHECKS:    lines of this business only
-- CALLED BY: the local server's print worker (its own role)
-- ACCESS:    SECURITY DEFINER (0128), granted only to fasolya_local_server, never to logins. SET search_path = ''. The cloud
--            wrapper mark_lines_printed_cloud is the printer server's way in cloud mode.
--            Why its own rights: the shop PC's role may not write any table itself (WRITE-FLOW RULE); with the caller's
--            rights every call from it was refused (permission denied).
-- ERRORS:    those of fn_block_on_lockdown

CREATE FUNCTION public.mark_lines_printed(p_id_business bigint, p_ids bigint[])
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_n integer;
BEGIN
  PERFORM public.fn_block_on_lockdown(p_id_business);
  -- a line's ticket, or the "cancelled" ticket of a line cancelled after it printed (CANCEL TICKET RULE, 0337)
  UPDATE public.reservation_order SET is_printed = true, is_cancel_printed = true, updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id = ANY (COALESCE(p_ids, '{}')) AND (NOT is_printed OR NOT is_cancel_printed);
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN pg_catalog.jsonb_build_object('marked', v_n);
END
$$;
ALTER FUNCTION public.mark_lines_printed(bigint, bigint[]) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.mark_lines_printed(bigint, bigint[]) FROM PUBLIC;
