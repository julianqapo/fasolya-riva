-- 0325_barrier_repair_parents_first
--
-- RUNS ON: local
-- WHAT:    sync_barrier_compare answers the tables that differ from the cloud parents first: a table after every synced table
--          it points to by a foreign key (the longest chain of parents above it, then the name), not in alphabetical order.
--          The sync worker queues them again in that order (sync_barrier_requeue, SYNC BARRIER step 4b).
-- WHY:     The cloud checks every foreign key at once and sends nothing past a refused row (apply_sync_batch), so a child
--          table queued before its parent stopped the sync for good. It cannot happen while sync works as designed (every
--          change goes in the order it was saved: sql_test/attack/REPORT.md row 75); this is the repair step, which runs only
--          after something else went wrong, and it must not make that worse (owner, 2026-12-14). Example: the cloud lacks
--          table 12 (place.id = 12) and its booking (booking.id_place = 12); "booking" came before "place", the booking was
--          refused for its missing place, and table 12 waited behind it forever.
-- SAFE:    Same inputs, same output shape, same checks and locks; only the order of the list changes. No table changes; no
--          row is touched.
-- MATCHES: sql/rpc/sync_barrier_compare.sql; sql/RULES.md SYNC BARRIER step 4b
-- TESTS:   sql_test/70_sync.sql (booking and place both differ: place first; every table differing: each after its parents);
--          sql_test/attack/47_move_to_cloud.sql M07 (no loop of foreign keys between synced tables)

-- rpc/sync_barrier_compare.sql
CREATE OR REPLACE FUNCTION public.sync_barrier_compare(p_id_business bigint, p_cloud jsonb)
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
      FROM (SELECT tbl, pg_catalog.max(depth) AS depth FROM chain GROUP BY tbl) x), '[]'::jsonb));
END
$$;
ALTER FUNCTION public.sync_barrier_compare(bigint, jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.sync_barrier_compare(bigint, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.sync_barrier_compare(bigint, jsonb) TO fasolya_local_server;
