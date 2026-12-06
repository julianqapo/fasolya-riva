-- fn_shop_pc_id(p_secret text) RETURNS uuid
--
-- RUNS ON:   cloud only
-- PURPOSE:   SHOP PC SECRET RULE: turns a shop PC's secret into its id, the fingerprint the cloud keeps
--            (business_sync.id_local_server, pending_local_server): the first 16 bytes of the secret's SHA-256. The secret
--            itself is saved nowhere on the cloud, and nobody can get back from the id to the secret.
--            Why: the id is shown to the approving owner and written in the Log, which staff with view_reports read; it must
--            not be enough to act as the PC.
-- INPUTS:    p_secret: what the PC makes from its own key and sends (shop-pc/server/src/start/pairing.ts makes the same id from it)
-- OUTPUT:    the id; NULL for anything that is not a secret (43 letters, digits, - or _: 32 bytes)
-- TABLES:    none
-- LOCKS:     none
-- CHECKS:    the shape above
-- CALLED BY: request_local_server, check_local_server
-- ACCESS:    internal; no login may call it
-- ERRORS:    none

CREATE FUNCTION public.fn_shop_pc_id(p_secret text)
RETURNS uuid
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT CASE WHEN p_secret ~ '^[A-Za-z0-9_-]{43}$'
    THEN pg_catalog.encode(pg_catalog.substring(pg_catalog.sha256(pg_catalog.convert_to(p_secret, 'UTF8')), 1, 16), 'hex')::uuid END
$$;
ALTER FUNCTION public.fn_shop_pc_id(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_shop_pc_id(text) FROM PUBLIC;
