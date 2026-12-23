-- 0399_dns_call_limit
--
-- RUNS ON: cloud
-- WHAT:    server_dns_name counts each call in business_sync (dns_calls, dns_calls_since: 0398) and refuses the 61st of
--          one business's shop PC within an hour with DNS_LIMIT; a new hour begins with the first call after it.
-- WHY:     Review, 2026-12-22 (DNS CALL LIMIT RULE): the shop-pc-dns cloud function asks it before every write, and each
--          write makes two to four requests to the DNS provider with the one key every shop shares. Example: one approved
--          PC asks in a loop; the provider refuses the key for everybody, and Riva's PC cannot point its name to its new
--          address after a power cut.
--          Why 60: a PC asks at its start, when its address changes (again every 5 minutes while that fails) and twice for
--          each certificate try (at most every 15 minutes), about 20 an hour at worst.
-- SAFE:    No input changes. A working PC never reaches 60; one that does waits for the rest of the hour and tries again
--          by itself (it serves the certificate it holds meanwhile).
-- MATCHES: sql/rpc/server_dns_name.sql
-- TESTS:   sql_test/attack/50_server_dns_name.sql

-- sql/rpc/server_dns_name.sql
CREATE OR REPLACE FUNCTION public.server_dns_name()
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
