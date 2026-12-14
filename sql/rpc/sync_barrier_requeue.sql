-- sync_barrier_requeue(p_id_business bigint, p_table text) RETURNS integer
--
-- RUNS ON:   local only
-- PURPOSE:   SYNC BARRIER step 4b: a table that differs from the cloud is repaired once: every row of the business in it is
--            queued again ('upsert', the whole row, as fn_sync_enqueue writes it, in primary key order) and the worker sends
--            them. The cloud overwrites a changed row and inserts a missing one; an append-only row that really differs stops
--            the batch as an id collision (CONFLICT HANDLING), which the comparison after it then reports.
-- INPUTS:    the business (the shop PC's own); the table (one of the comparison's list)
-- OUTPUT:    the rows queued
-- TABLES:    sync_queue (insert), that table (read), business_sync (read)
-- LOCKS:     none: the business is locked, so no write can add rows meanwhile, and only the one sync worker calls it
-- CHECKS:    the business locked (SYNC_NOT_LOCKED); a table of the list (INVALID_VALUE; the name is then used only as found
--            there)
-- CALLED BY: the local server's sync worker (shop-pc/server/src/cloud/sync.ts), its own role, once for each table that
--            differs, in the order sync_barrier_compare answers them (parents first, 0325)
-- ACCESS:    SECURITY DEFINER, granted only to fasolya_local_server, never to logins. SET search_path = ''.
-- ERRORS:    SYNC_NOT_LOCKED, INVALID_VALUE

CREATE FUNCTION public.sync_barrier_requeue(p_id_business bigint, p_table text)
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
  RETURN v_n;
END
$$;
ALTER FUNCTION public.sync_barrier_requeue(bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.sync_barrier_requeue(bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.sync_barrier_requeue(bigint, text) TO fasolya_local_server;
