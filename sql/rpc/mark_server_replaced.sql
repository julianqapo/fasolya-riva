-- mark_server_replaced(p_id_business bigint) RETURNS void
--
-- RUNS ON:   local only
-- PURPOSE:   ONE ACTIVE SERVER RULE point 3: the cloud refused this shop PC with SERVER_REPLACED (a newer PC was approved,
--            or the business went back to cloud). It sets business_sync.is_replaced, so fn_block_on_lockdown refuses every
--            write here for good (SERVER_REPLACED) and the sync worker stops: two servers never number new rows at once.
-- INPUTS:    the business (the shop PC's own)
-- OUTPUT:    none
-- TABLES:    business_sync (update)
-- LOCKS:     the business lock, so no write is half way while the PC switches itself off
-- CHECKS:    none: it only ever switches off
-- CALLED BY: the local server program (pairing, the sync worker, any cloud call answered SERVER_REPLACED), its own role
-- ACCESS:    SECURITY DEFINER, granted only to fasolya_local_server, never to logins. SET search_path = ''.
-- ERRORS:    none

CREATE FUNCTION public.mark_server_replaced(p_id_business bigint)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM pg_catalog.pg_advisory_xact_lock(p_id_business);
  UPDATE public.business_sync SET is_replaced = true, updated_at = pg_catalog.now() WHERE id_business = p_id_business AND NOT is_replaced;
END
$$;
ALTER FUNCTION public.mark_server_replaced(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.mark_server_replaced(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.mark_server_replaced(bigint) TO fasolya_local_server;
