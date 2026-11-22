-- 0031_mirror_guard_when_origin_unset
--
-- RUNS ON: both
-- WHAT:    fn_mirror_guard now treats an empty app.origin as the cloud ("not local"), like every other app.origin check.
-- WHY:     SYNC LOCK GUARD: hosted Supabase refuses ALTER DATABASE ... SET app.origin, so app.origin is empty on the
--          real cloud and the old test "= 'cloud'" never fired there. Example: a waiter on restaurant.fasolya.com adds a
--          line to a hybrid business's cloud copy; the cloud accepts it and the next sync from the local server
--          overwrites or clashes with it. Found on the dev project, 2026-11-22.
-- MATCHES: sql/triggers/fn_mirror_guard.sql

CREATE OR REPLACE FUNCTION public.fn_mirror_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := CASE WHEN TG_OP = 'DELETE' THEN OLD.id_business ELSE NEW.id_business END;
BEGIN
  -- "not local" means cloud: hosted Supabase cannot set app.origin, so it is empty there (0031)
  IF pg_catalog.current_setting('app.origin', true) IS DISTINCT FROM 'local'
     AND EXISTS (SELECT 1 FROM public.business WHERE id = v_biz AND sync_type = 'hybrid') THEN
    PERFORM public.fn_raise('HYBRID_READ_ONLY',
      pg_catalog.format('business %s is hybrid: its cloud copy is read-only, write to the local server', v_biz), TG_TABLE_NAME, NULL);
  END IF;
  RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END
$$;
