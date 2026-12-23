-- server_dns_name() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Local address and HTTPS (CLAUDE.md section 2): the shop-pc-dns cloud function asks it, with the caller's own
--            login, which name the caller may set DNS records for: the business's active shop PC gets its business's link
--            name (<organization_slug>.local.fasolya.com and its _acme-challenge record), nobody else gets any. Why: only the
--            cloud holds the DNS provider's key, and it must write records only for that device's own business's name, so a
--            copied device token can never point another shop's name elsewhere.
--            It also counts the call: at most 60 an hour for one business's shop PC (DNS CALL LIMIT RULE, 0399). Why: every
--            shop's records are written with one key, which the provider limits. Example: one PC asking in a loop used the
--            key up, and Riva's PC could not point its name to its new address after a power cut.
-- INPUTS:    none (the business from the login)
-- OUTPUT:    {"slug": the business's link name}
-- TABLES:    business (read), business_sync (read through fn_server_login; update of dns_calls, dns_calls_since)
-- LOCKS:     the business lock (fn_server_login), before the count is read: two calls at the same moment count each other
-- CHECKS:    the business's active local server (NO_PERMISSION, SERVER_REPLACED); the business open (BUSINESS_CLOSED);
--            fewer than 60 calls in the hour that began at dns_calls_since (DNS_LIMIT; a new hour begins with the first
--            call after it)
-- CALLED BY: cloud/functions/shop-pc-dns, with the shop PC's device token
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business from the login, never from
--            inputs (RPC ONLY RULE). Refuses every login that is not the business's active local server. Writes only its
--            own count; no Log row (the shop PC's own step, not anyone's change).
-- ERRORS:    NO_PERMISSION, SERVER_REPLACED, BUSINESS_CLOSED, DNS_LIMIT

CREATE FUNCTION public.server_dns_name()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login(); b record; v_calls integer;
BEGIN
  SELECT organization_slug, closed_at INTO b FROM public.business WHERE id = v_biz;
  IF b.closed_at IS NOT NULL THEN PERFORM public.fn_raise('BUSINESS_CLOSED', 'a closed business has no shop PC address', 'business', v_biz); END IF;
  -- DNS CALL LIMIT RULE: this hour's calls so far (0 once the hour is over), read under the business lock
  SELECT CASE WHEN dns_calls_since > pg_catalog.now() - interval '1 hour' THEN dns_calls ELSE 0 END INTO v_calls
    FROM public.business_sync WHERE id_business = v_biz;
  IF v_calls >= 60 THEN
    PERFORM public.fn_raise('DNS_LIMIT', 'this shop PC asked for its DNS records 60 times within an hour', 'business_sync', v_biz);
  END IF;
  UPDATE public.business_sync
     SET dns_calls = v_calls + 1, dns_calls_since = CASE WHEN v_calls = 0 THEN pg_catalog.now() ELSE dns_calls_since END
   WHERE id_business = v_biz;
  RETURN pg_catalog.jsonb_build_object('slug', b.organization_slug);
END
$$;
ALTER FUNCTION public.server_dns_name() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.server_dns_name() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.server_dns_name() TO authenticated;
