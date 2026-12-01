-- server_dns_name() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Local address and HTTPS (CLAUDE.md section 2): the shop-pc-dns cloud function asks it, with the caller's own
--            login, which name the caller may set DNS records for: the business's active shop PC gets its business's link
--            name (<organization_slug>.local.fasolya.com and its _acme-challenge record), nobody else gets any. Why: only the
--            cloud holds the DNS provider's key, and it must write records only for that device's own business's name, so a
--            copied device token can never point another shop's name elsewhere.
-- INPUTS:    none (the business from the login)
-- OUTPUT:    {"slug": the business's link name}
-- TABLES:    business (read), business_sync (read, through fn_server_login)
-- LOCKS:     the business lock (fn_server_login)
-- CHECKS:    the business's active local server (NO_PERMISSION, SERVER_REPLACED); the business open (BUSINESS_CLOSED)
-- CALLED BY: cloud/functions/shop-pc-dns, with the shop PC's device token
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business from the login, never from
--            inputs (RPC ONLY RULE). Refuses every login that is not the business's active local server. Reads only.
-- ERRORS:    NO_PERMISSION, SERVER_REPLACED, BUSINESS_CLOSED

CREATE FUNCTION public.server_dns_name()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login(); b record;
BEGIN
  SELECT organization_slug, closed_at INTO b FROM public.business WHERE id = v_biz;
  IF b.closed_at IS NOT NULL THEN PERFORM public.fn_raise('BUSINESS_CLOSED', 'a closed business has no shop PC address', 'business', v_biz); END IF;
  RETURN pg_catalog.jsonb_build_object('slug', b.organization_slug);
END
$$;
ALTER FUNCTION public.server_dns_name() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.server_dns_name() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.server_dns_name() TO authenticated;
