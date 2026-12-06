-- mark_bill_printed(p_id_business bigint, p_id_reservation bigint, p_since timestamptz) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   BILL PRINT RULE: AFTER the bills printer took a bill or a receipt, it no longer waits. Print first, clear second,
--            so a failed print is never lost. Compare-and-set on the time it waited since: a bill asked again, or a receipt
--            asked again with "Print again", while the first was printing keeps its new wait and prints once more. Clearing
--            one that no longer waits changes nothing.
-- INPUTS:    the business; the bill; the time it waited since, as fn_bill_prints gave it
-- OUTPUT:    {"marked": 0 or 1}
-- TABLES:    reservation (update bill_print_at, receipt_print_at)
-- LOCKS:     the business lock (fn_block_on_lockdown); the bill (one UPDATE, compare-and-set)
-- CHECKS:    the bill in this business only
-- RECORD:    no Log row: it records no person's action, only that a paper came out (like mark_lines_printed)
-- CALLED BY: the local server's print worker (its own role); mark_bill_printed_cloud
-- ACCESS:    SECURITY DEFINER, granted only to fasolya_local_server, never to logins. SET search_path = ''.
-- ERRORS:    those of fn_block_on_lockdown

CREATE FUNCTION public.mark_bill_printed(p_id_business bigint, p_id_reservation bigint, p_since timestamptz)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_n integer;
BEGIN
  PERFORM public.fn_block_on_lockdown(p_id_business);
  UPDATE public.reservation
     SET bill_print_at = CASE WHEN bill_print_at = p_since THEN NULL ELSE bill_print_at END,
         receipt_print_at = CASE WHEN receipt_print_at = p_since THEN NULL ELSE receipt_print_at END
   WHERE id_business = p_id_business AND id = p_id_reservation AND (bill_print_at = p_since OR receipt_print_at = p_since);
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN pg_catalog.jsonb_build_object('marked', v_n);
END
$$;
ALTER FUNCTION public.mark_bill_printed(bigint, bigint, timestamptz) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.mark_bill_printed(bigint, bigint, timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.mark_bill_printed(bigint, bigint, timestamptz) TO fasolya_local_server;
