-- 0054_customer_name_hidden_from_staff
--
-- RUNS ON: cloud
-- WHAT:    Logins read only id, nickname, theme_id, color_mode, is_deleted, deleted_at and created_at of customer; name and
--          email are no longer readable from the table by anyone (CUSTOMER NAME READ RULE). The customer reads their own
--          name and email through the new get_my_profile().
-- WHY:     Owner's decision, 2026-11-22. Customers show each other only a nickname, but any active staff login read the real
--          name and email of everyone who ever joined or ordered at that business. Example: Sara used the app once, as
--          "SunnyS", two years ago; a new waiter read "Sara Ahmed, sara.ahmed@gmail.com". Found by the attack plan,
--          round 2 (G5). A column added to customer later is added to this SELECT list in the same migration (a column
--          grant does not cover new columns).
-- MATCHES: sql/tables/customer.sql, sql/rpc/get_my_profile.sql; sql/RULES.md CUSTOMER NAME READ RULE

REVOKE SELECT ON public.customer FROM authenticated;
GRANT SELECT (id, nickname, theme_id, color_mode, is_deleted, deleted_at, created_at) ON public.customer TO authenticated;

CREATE FUNCTION public.get_my_profile()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid;
BEGIN
  v_me := public.fn_customer_login();
  RETURN (SELECT pg_catalog.jsonb_build_object('id', c.id, 'name', c.name, 'email', c.email, 'nickname', c.nickname,
            'theme_id', c.theme_id, 'color_mode', c.color_mode) FROM public.customer c WHERE c.id = v_me);
END
$$;
ALTER FUNCTION public.get_my_profile() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_my_profile() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_my_profile() TO authenticated;
