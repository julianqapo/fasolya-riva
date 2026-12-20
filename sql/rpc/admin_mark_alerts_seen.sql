-- admin_mark_alerts_seen(p_ids bigint[]) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   An admin opened these alerts (the alerts page, the bell): they no longer count on the bell, for every admin.
--            Not a change to anything a business or an admin owns, so it needs no fresh code and keeps no admin_action row
--            (ADMIN LOGIN RULE point 8), as an admin's device is not (admin_save_push_subscription).
--            Example: Sara opens the bell's two alerts; the bell shows 0 on Ali's phone too.
-- INPUTS:    p_ids  the alerts opened (1 to 500)
-- OUTPUT:    {"seen": how many were not seen before}; an alert already seen, or an id that is not an alert, is left as it is
--            (two admins opening the same alert, or a "Try again", mark it once)
-- TABLES:    admin_alert (update seen_at)
-- LOCKS:     the rows it marks (one UPDATE ... WHERE seen_at IS NULL: compare-and-set)
-- CHECKS:    an admin (fn_admin_login(false)); 1 to 500 ids, none empty (INVALID_VALUE)
-- CALLED BY: the admin app
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = ''.
-- ERRORS:    NO_PERMISSION, EMAIL_LOGIN_NEEDED, INVALID_VALUE

CREATE FUNCTION public.admin_mark_alerts_seen(p_ids bigint[])
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_n integer;
BEGIN
  PERFORM public.fn_admin_login(false);
  IF COALESCE(pg_catalog.cardinality(p_ids), 0) NOT BETWEEN 1 AND 500 OR pg_catalog.array_position(p_ids, NULL) IS NOT NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', '1 to 500 alerts, none empty', 'admin_alert', NULL);
  END IF;
  UPDATE public.admin_alert SET seen_at = pg_catalog.now() WHERE id = ANY (p_ids) AND seen_at IS NULL;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN pg_catalog.jsonb_build_object('seen', v_n);
END
$$;
ALTER FUNCTION public.admin_mark_alerts_seen(bigint[]) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_mark_alerts_seen(bigint[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_mark_alerts_seen(bigint[]) TO authenticated;
