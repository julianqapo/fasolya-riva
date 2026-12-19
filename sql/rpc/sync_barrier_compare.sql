-- sync_barrier_compare(p_id_business bigint, p_cloud jsonb) RETURNS jsonb
--
-- RUNS ON:   local only
-- PURPOSE:   SYNC BARRIER step 4a: under the lock, with nothing waiting, this PC's checksum (its row count since 0240) of every table of the list
--            (fn_sync_compare_columns, the Log included) against the cloud's (get_sync_checksum); answers the tables that
--            differ. It writes nothing: the worker repairs them once (sync_barrier_requeue) and compares again, and only a
--            second difference refuses the switch (sync_barrier_end, false).
--            The tables that differ come parents first (0325): a table after every synced table it points to by a foreign key
--            (the longest chain of parents above it, then the name), because the worker queues them again in this order. Why:
--            the cloud checks every foreign key at once and sends nothing past a refused row, so a child table sent first stopped
--            the sync for good. Example: the cloud lacks table 12 (place) and its booking; in alphabetical order the booking went
--            first, was refused for its missing place, and table 12 waited behind it forever.
-- INPUTS:    the business (the shop PC's own); the cloud's checksums ({table name: checksum}), one for every table of the list
-- OUTPUT:    {"mismatches": [table names, parents first], "repaired": bool}. repaired (0334): the differing tables were already
--            queued again under this same lock (business_sync.lockdown_repaired_at at or after lockdown_started_at, written by
--            sync_barrier_requeue's last call), so the worker refuses instead of repairing twice, even after a restart. A mark
--            from an earlier lock never counts: each lock starts again.
-- TABLES:    business_sync, sync_queue (read), the synced tables (read, through fn_sync_checksum), pg_constraint (their foreign keys)
-- LOCKS:     none: the business is locked (no write can start) and only the one sync worker calls it
-- CHECKS:    the business locked and nothing waiting (SYNC_NOT_LOCKED: comparing then means nothing); a checksum from the cloud
--            for every table of the list (INVALID_VALUE)
-- CALLED BY: nothing since 2026-12-19 (owner; before, the shop PC's sync worker under the move's lock):
--            nothing is counted against the cloud, daily or before the move: an empty sync queue already says the cloud has
--            everything (sql/RULES.md: SYNC HEALTH RULE, SYNC BARRIER step 4). Kept because the schema only grows (CLAUDE.md
--            section 2, Database rules 1).
-- ACCESS:    SECURITY DEFINER, granted only to fasolya_local_server, never to logins. SET search_path = ''.
-- ERRORS:    SYNC_NOT_LOCKED, INVALID_VALUE

CREATE FUNCTION public.sync_barrier_compare(p_id_business bigint, p_cloud jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_tables jsonb := public.fn_sync_compare_columns(true); v_bad text[] := '{}'; t text;
BEGIN
  IF NOT COALESCE((SELECT is_lockdown_mode FROM public.business_sync WHERE id_business = p_id_business), false)
     OR EXISTS (SELECT 1 FROM public.sync_queue WHERE id_business = p_id_business AND status <> 'completed') THEN
    PERFORM public.fn_raise('SYNC_NOT_LOCKED', 'compare only while locked with nothing waiting', 'business_sync', p_id_business);
  END IF;
  IF pg_catalog.jsonb_typeof(p_cloud) IS DISTINCT FROM 'object'
     OR EXISTS (SELECT 1 FROM pg_catalog.jsonb_object_keys(v_tables) k WHERE pg_catalog.jsonb_typeof(p_cloud -> k) IS DISTINCT FROM 'string') THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the cloud''s checksum of every table of the list', 'business_sync', p_id_business);
  END IF;
  FOR t IN SELECT pg_catalog.jsonb_object_keys(v_tables) ORDER BY 1 LOOP
    IF public.fn_sync_checksum(t, p_id_business, ARRAY(SELECT pg_catalog.jsonb_array_elements_text(v_tables -> t))) IS DISTINCT FROM p_cloud ->> t THEN
      v_bad := v_bad || t;
    END IF;
  END LOOP;
  -- parents first: each table after the longest chain of synced tables it points to (a table's own parent, such as a
  -- reservation_order's parent_order_id, is not counted: sync_barrier_requeue sends a table's rows in primary key order)
  RETURN pg_catalog.jsonb_build_object('mismatches', COALESCE((
    WITH RECURSIVE edge AS (
      SELECT DISTINCT ch.relname::text COLLATE pg_catalog."default" AS child, pa.relname::text COLLATE pg_catalog."default" AS parent
        FROM pg_catalog.pg_constraint k
        JOIN pg_catalog.pg_class ch ON ch.oid = k.conrelid
        JOIN pg_catalog.pg_class pa ON pa.oid = k.confrelid
       WHERE k.contype = 'f' AND k.conrelid <> k.confrelid
         AND ch.relnamespace = 'public'::pg_catalog.regnamespace AND pa.relnamespace = 'public'::pg_catalog.regnamespace
         AND v_tables ? ch.relname::text AND v_tables ? pa.relname::text),
    chain (tbl, depth, path) AS (
      SELECT b, 0, ARRAY[b] FROM pg_catalog.unnest(v_bad) b
      UNION ALL
      SELECT c.tbl, c.depth + 1, c.path || e.parent
        FROM chain c JOIN edge e ON e.child = c.path[pg_catalog.array_length(c.path, 1)]
       WHERE e.parent <> ALL (c.path))   -- never round a loop of foreign keys (none today: guard M07)
    SELECT pg_catalog.jsonb_agg(x.tbl ORDER BY x.depth, x.tbl)
      FROM (SELECT tbl, pg_catalog.max(depth) AS depth FROM chain GROUP BY tbl) x), '[]'::jsonb),
    'repaired', COALESCE((SELECT lockdown_repaired_at >= lockdown_started_at FROM public.business_sync WHERE id_business = p_id_business), false));
END
$$;
ALTER FUNCTION public.sync_barrier_compare(bigint, jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.sync_barrier_compare(bigint, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.sync_barrier_compare(bigint, jsonb) TO fasolya_local_server;
