-- custom_access_token_hook(event jsonb) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Supabase's access token hook: before a login pass is issued, adds id_business and id_staff for a staff
--            login ({username}@{organization_slug}.invalid → that business's staff row by slug + username) or the
--            owner (business.email). Customers get no business claims. Claims never come from user_metadata, which
--            a user can edit.
-- INPUTS:    the event Supabase sends (user id, email in the claims)
-- OUTPUT:    the event with its claims
-- TABLES:    business, staff (read)
-- LOCKS:     none
-- CHECKS:    an active, not removed staff row; a closed business gets no claims
-- CALLED BY: Supabase Auth (role supabase_auth_admin)
-- ACCESS:    internal, never granted. SET search_path = ''. Granted only to supabase_auth_admin, never to logins.
-- ERRORS:    none

CREATE FUNCTION public.custom_access_token_hook(event jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_email text := pg_catalog.lower(event -> 'claims' ->> 'email'); v_claims jsonb := event -> 'claims'; v_biz bigint; v_staff bigint;
BEGIN
  IF v_email LIKE '%@%.invalid' THEN
    SELECT s.id_business, s.id INTO v_biz, v_staff FROM public.staff s JOIN public.business b ON b.id = s.id_business
     WHERE b.organization_slug = pg_catalog.split_part(pg_catalog.split_part(v_email, '@', 2), '.invalid', 1)
       AND s.username = pg_catalog.split_part(v_email, '@', 1) AND s.is_active AND NOT s.is_deleted AND b.closed_at IS NULL;
  ELSE
    SELECT s.id_business, s.id INTO v_biz, v_staff FROM public.staff s JOIN public.business b ON b.id = s.id_business
     WHERE b.email = v_email AND s.is_admin AND b.closed_at IS NULL;
  END IF;
  v_claims := v_claims - 'id_business' - 'id_staff' - 'login_kind';
  IF v_staff IS NOT NULL THEN
    v_claims := v_claims || pg_catalog.jsonb_build_object('id_business', v_biz, 'id_staff', v_staff);
  END IF;
  RETURN pg_catalog.jsonb_set(event, '{claims}', v_claims);
END
$$;
ALTER FUNCTION public.custom_access_token_hook(jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.custom_access_token_hook(jsonb) FROM PUBLIC;
