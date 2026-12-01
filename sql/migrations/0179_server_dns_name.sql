-- 0179_server_dns_name
--
-- RUNS ON: cloud
-- WHAT:    server_dns_name: the business's active shop PC learns which name the shop-pc-dns cloud function will set records
--          for (its business's link name); every other login is refused.
-- WHY:     The shop PC gets a real certificate for <slug>.local.fasolya.com (Let's Encrypt, DNS proof) and its name points to
--          its address on the shop's network; only the cloud holds the DNS key, and only for that device's own name
--          (CLAUDE.md section 2, Local address and HTTPS). Example: Riva's PC can set riva.local.fasolya.com, never
--          adam.local.fasolya.com.
-- MATCHES: sql/rpc/server_dns_name.sql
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
