-- sync_barrier_compare(p_id_business bigint, p_cloud jsonb) RETURNS jsonb
--
-- RUNS ON:   local only
-- PURPOSE:   SYNC BARRIER step 4a: under the lock, with nothing waiting, this PC's checksum (its row count since 0240) of every table of the list
--            (fn_sync_compare_columns, the Log included) against the cloud's (get_sync_checksum); answers the tables that
--            differ. It writes nothing: the worker repairs them once (sync_barrier_requeue) and compares again, and only a
--            second difference refuses the switch (sync_barrier_fail).
-- INPUTS:    the business (the shop PC's own); the cloud's checksums ({table name: checksum}), one for every table of the list
-- OUTPUT:    {"mismatches": [table names]}
-- TABLES:    business_sync, sync_queue (read), the synced tables (read, through fn_sync_checksum)
-- LOCKS:     none: the business is locked (no write can start) and only the one sync worker calls it
-- CHECKS:    the business locked and nothing waiting (SYNC_NOT_LOCKED: comparing then means nothing); a checksum from the cloud
--            for every table of the list (INVALID_VALUE)
-- CALLED BY: the local server's sync worker (shop-pc/server/src/cloud/sync.ts), its own role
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
  RETURN pg_catalog.jsonb_build_object('mismatches', pg_catalog.to_jsonb(v_bad));
END
$$;
ALTER FUNCTION public.sync_barrier_compare(bigint, jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.sync_barrier_compare(bigint, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.sync_barrier_compare(bigint, jsonb) TO fasolya_local_server;
