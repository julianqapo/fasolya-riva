-- fn_mark_closed_bills_printed(p_id_business bigint) RETURNS integer
--
-- RUNS ON:   both
-- PURPOSE:   PRINT TICKET RULE, PRINTED BY 7 AM (owner, 2026-12-02): every line still not printed on a bill that closed
--            before 7:00 this morning, in the business's own time zone, is marked printed. Run by run_daily_jobs every
--            hour; the first run after 7:00 does the work, the others find nothing.
--            Why: a closed bill's customer has paid and left, so a ticket for it must never print later. Example: Adam's
--            café works three months on the cloud, then gets a shop PC and gives the kitchen a printer; without this the
--            printer would print three months of old orders, oldest first, and tonight's orders would wait behind them.
--            Why at 7 am and not at closing: a takeaway paid at the counter is cooked after it is paid; if the printer is
--            out of paper then, its ticket must still print once the paper is back.
--            The same for the bills printer (BILL PRINT RULE, 0241): a bill or receipt still waiting since before 7:00 is
--            not printed any more. Why: the customer has left; a printer back on in the morning must not print last night's
--            bills before the first breakfast's.
-- INPUTS:    the business (from run_daily_jobs)
-- OUTPUT:    how many lines were marked
-- TABLES:    reservation (update: the print waits), reservation_order (update), business (read)
-- LOCKS:     the bills whose wait it drops, in their own UPDATE first (bill before its lines, LOCK BEFORE READ order); the
--            lines it marks, in its one UPDATE (compare-and-set: … AND NOT is_printed). The bill is not locked: a
--            closed bill never opens again and takes no new line (BILL_CLOSED, fn_reservation_order_guard), so its
--            closed state cannot change under the UPDATE.
-- CHECKS:    none (internal)
-- RECORD:    no Log row: it records no person's action, only that a ticket is no longer due (like mark_lines_printed)
-- CALLED BY: run_daily_jobs
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    none

CREATE FUNCTION public.fn_mark_closed_bills_printed(p_id_business bigint)
RETURNS integer
LANGUAGE sql
SET search_path = ''
AS $$
  UPDATE public.reservation r
     SET bill_print_at = CASE WHEN r.bill_print_at < c.at THEN NULL ELSE r.bill_print_at END,
         receipt_print_at = CASE WHEN r.receipt_print_at < c.at THEN NULL ELSE r.receipt_print_at END
    FROM (SELECT (pg_catalog.date_trunc('day', (pg_catalog.now() AT TIME ZONE b.timezone) - interval '7 hours') + interval '7 hours')
                   AT TIME ZONE b.timezone AS at
            FROM public.business b WHERE b.id = p_id_business) c
   WHERE r.id_business = p_id_business AND (r.bill_print_at < c.at OR r.receipt_print_at < c.at);
  WITH cut AS (
    -- the latest 7:00 that has passed, in the business's time zone
    SELECT (pg_catalog.date_trunc('day', (pg_catalog.now() AT TIME ZONE b.timezone) - interval '7 hours') + interval '7 hours')
             AT TIME ZONE b.timezone AS at
      FROM public.business b WHERE b.id = p_id_business
  ), done AS (
    -- a "cancelled" ticket still waiting is dropped with them (CANCEL TICKET RULE, 0337): the bill was paid long ago
    UPDATE public.reservation_order o SET is_printed = true, is_cancel_printed = true, updated_at = pg_catalog.now()
      FROM public.reservation r, cut
     WHERE o.id_business = p_id_business AND (NOT o.is_printed OR NOT o.is_cancel_printed)
       AND r.id_business = o.id_business AND r.id = o.id_reservation AND r.is_discharged AND r.discharged_at < cut.at
    RETURNING o.id
  )
  SELECT pg_catalog.count(*)::integer FROM done
$$;
ALTER FUNCTION public.fn_mark_closed_bills_printed(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_mark_closed_bills_printed(bigint) FROM PUBLIC;
