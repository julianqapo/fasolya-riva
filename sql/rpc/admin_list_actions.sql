-- admin_list_actions(p_offset integer) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The admin app's record of what every admin did (admin_action, ADMIN TABLE RULE point 4): a month added or taken
--            back, an admin or an alert address added or removed, with who, when and the reason typed. Newest first, 20 at a
--            time, counted in the database (TABLE READ RULE; one order only, so no sort to choose).
--            Example: Adam's paid time moved back; the record shows Sara took back his month at 10:12, "added to Adam by
--            mistake, meant for Riva".
-- INPUTS:    p_offset  the rows the screen already has (0 to 100,000)
-- OUTPUT:    {"rows": [20 rows: id, created_at, admin_email, action, id_business, business_name, reason, details],
--            "total": every row}
-- TABLES:    admin_action, admin_user, business (read)
-- LOCKS:     none (reads only)
-- CHECKS:    an admin (fn_admin_login(false)); an offset of 0 to 100,000 (INVALID_VALUE)
-- CALLED BY: the admin app
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = ''.
-- ERRORS:    NO_PERMISSION, EMAIL_LOGIN_NEEDED, INVALID_VALUE

CREATE FUNCTION public.admin_list_actions(p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.fn_admin_login(false);
  IF COALESCE(p_offset, -1) NOT BETWEEN 0 AND 100000 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'an offset of 0 to 100,000', NULL, NULL);
  END IF;
  RETURN pg_catalog.jsonb_build_object(
    'rows', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', r.id, 'created_at', r.created_at,
               'admin_email', r.admin_email, 'action', r.action, 'id_business', r.id_business, 'business_name', r.business_name,
               'reason', r.reason, 'details', r.details) ORDER BY r.created_at DESC, r.id DESC)
             FROM (SELECT a.*, u.email AS admin_email, b.name::text AS business_name
                     FROM public.admin_action a JOIN public.admin_user u ON u.id = a.id_admin_user
                     LEFT JOIN public.business b ON b.id = a.id_business
                    ORDER BY a.created_at DESC, a.id DESC OFFSET p_offset LIMIT 20) r), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM public.admin_action));
END
$$;
ALTER FUNCTION public.admin_list_actions(integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_list_actions(integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_list_actions(integer) TO authenticated;
