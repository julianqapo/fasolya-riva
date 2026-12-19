-- sync_barrier_requeue(p_id_business bigint, p_table text, p_last boolean DEFAULT false) RETURNS integer
--
-- RUNS ON:   local only
-- PURPOSE:   SYNC BARRIER step 4b: a table that differs from the cloud is repaired once: every row of the business in it is
--            queued again ('upsert', the whole row, as fn_sync_enqueue writes it, in primary key order) and the worker sends
--            them. The cloud overwrites a changed row and inserts a missing one; an append-only row that really differs stops
--            the batch as an id collision (CONFLICT HANDLING), which the comparison after it then reports.
--            p_last (0334): the worker's last table of the repair; it also marks the repair done for this lock
--            (business_sync.lockdown_repaired_at), so a restart never repairs a second time: sync_barrier_compare answers
--            "repaired" for this lock, and the worker then refuses instead. Why: the PC kept "already repaired" only in its memory; restarted in the middle of a move whose copies still differed, it
--            repaired every differing table a second time before refusing, and the restaurant stayed locked that much longer.
--            Example: Riva's PC restarts after the repair of a 20,000-row Log; after the restart it sent the Log again (the audit's 14).
--            Marked only with the last table, so a PC that stopped in the middle of the repair repairs again, whole.
-- INPUTS:    the business (the shop PC's own); the table (one of the comparison's list); whether it is the last (default no)
-- OUTPUT:    the rows queued
-- TABLES:    sync_queue (insert), that table (read), business_sync (read; lockdown_repaired_at with p_last)
-- LOCKS:     none: the business is locked, so no write can add rows meanwhile, and only the one sync worker calls it
-- CHECKS:    the business locked (SYNC_NOT_LOCKED); a table of the list (INVALID_VALUE; the name is then used only as found
--            there)
-- CALLED BY: nothing since 2026-12-19 (owner; before, the shop PC's sync worker once for each table that differed, in the
--            order sync_barrier_compare answered them): sending the same rows again never fixed a table that differed, and
--            an empty sync queue already says the cloud has everything (sql/RULES.md: SYNC BARRIER step 4). Kept because the
--            schema only grows (CLAUDE.md section 2, Database rules 1).
-- ACCESS:    SECURITY DEFINER, granted only to fasolya_local_server, never to logins. SET search_path = ''.
-- ERRORS:    SYNC_NOT_LOCKED, INVALID_VALUE

CREATE FUNCTION public.sync_barrier_requeue(p_id_business bigint, p_table text, p_last boolean DEFAULT false)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_pk text; v_n integer;
BEGIN
  IF NOT COALESCE((SELECT is_lockdown_mode FROM public.business_sync WHERE id_business = p_id_business), false) THEN
    PERFORM public.fn_raise('SYNC_NOT_LOCKED', 'repair only while locked', 'business_sync', p_id_business);
  END IF;
  IF p_table IS NULL OR NOT public.fn_sync_compare_columns(true) ? p_table THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a synced table', NULL, NULL);
  END IF;
  SELECT pg_catalog.string_agg(pg_catalog.quote_ident(a.attname), ', ' ORDER BY k.ord) INTO v_pk
    FROM pg_catalog.pg_index i CROSS JOIN LATERAL pg_catalog.unnest(i.indkey) WITH ORDINALITY k(attnum, ord)
    JOIN pg_catalog.pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = k.attnum
   WHERE i.indrelid = pg_catalog.format('public.%I', p_table)::regclass AND i.indisprimary;
  EXECUTE pg_catalog.format('INSERT INTO public.sync_queue (id_business, table_name, record_id, op, payload, next_attempt_at)
      SELECT $1, %L, (pg_catalog.to_jsonb(t) ->> ''id'')::bigint, ''upsert'', pg_catalog.to_jsonb(t), pg_catalog.now()
        FROM (SELECT * FROM public.%I WHERE id_business = $1 ORDER BY %s) t', p_table, p_table, v_pk) USING p_id_business;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  IF COALESCE(p_last, false) THEN
    UPDATE public.business_sync SET lockdown_repaired_at = pg_catalog.now(), updated_at = pg_catalog.now() WHERE id_business = p_id_business;
  END IF;
  RETURN v_n;
END
$$;
ALTER FUNCTION public.sync_barrier_requeue(bigint, text, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.sync_barrier_requeue(bigint, text, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.sync_barrier_requeue(bigint, text, boolean) TO fasolya_local_server;
