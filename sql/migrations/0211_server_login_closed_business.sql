-- 0211_server_login_closed_business
--
-- RUNS ON: cloud
-- WHAT:    fn_server_login, the first line of every function a shop PC calls on the cloud, also refuses a closed business
--          (BUSINESS_CLOSED).
-- WHY:     CLOSED BUSINESS RULE: nobody reads a closed business any more, also with a login issued before it closed. Staff and
--          the read policies were refused (0058, 0059), but the shop PC's own login still passed this check until its token ran out.
--          Example: Riva closes her restaurant; the old shop PC, sold with its disk, could still download her bills and customers.
-- SAFE:    Same inputs and answer; a business that is open sees no difference.
-- MATCHES: sql/rpc/fn_server_login.sql

CREATE OR REPLACE FUNCTION public.fn_server_login()
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v_claims jsonb := auth.jwt(); v_biz bigint; v_server uuid;
BEGIN
  IF COALESCE(v_claims ->> 'login_kind', '') NOT IN ('sync', 'server') THEN
    PERFORM public.fn_raise('NO_PERMISSION', 'not a local server login', NULL, NULL);
  END IF;
  v_biz := NULLIF(v_claims ->> 'id_business', '')::bigint;
  PERFORM pg_catalog.pg_advisory_xact_lock(v_biz);
  SELECT id_local_server INTO v_server FROM public.business_sync WHERE id_business = v_biz;
  IF v_server IS NULL OR v_server::text <> COALESCE(v_claims ->> 'id_local_server', '') THEN
    PERFORM public.fn_raise('SERVER_REPLACED', 'this server is not the business''s active server', 'business_sync', v_biz);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.business WHERE id = v_biz AND closed_at IS NULL) THEN
    PERFORM public.fn_raise('BUSINESS_CLOSED', 'the business is closed', 'business', v_biz);
  END IF;
  RETURN v_biz;
END
$$;
ALTER FUNCTION public.fn_server_login() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_server_login() FROM PUBLIC;
