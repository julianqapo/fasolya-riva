-- custom_access_token_hook(event jsonb) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Supabase's access token hook: before a login pass is issued, adds id_business and id_staff for the
--            owner (business.email). Only customers and the owner use Supabase Auth; staff log in through the server
--            (LOCAL LOGIN RULE), so no other email ever gets staff claims. Customers get no business claims. Claims
--            never come from user_metadata, which a user can edit. (Replaced, 0035: {username}@{slug}.invalid
--            emails also got that staff member's claims.)
-- INPUTS:    the event Supabase sends (user id, email in the claims)
-- OUTPUT:    the event with its claims
-- TABLES:    business, staff (read)
-- LOCKS:     none
-- CHECKS:    the business's owner row; a closed business gets no claims; a login made with a password gets no claims
--            (0186, EMAIL CODE LOGIN RULE: owners log in only with an email code; a password account can only come from
--            Supabase's own sign-up address, which proves nothing about the mailbox)
-- CALLED BY: Supabase Auth (role supabase_auth_admin)
-- ACCESS:    internal, never granted. SET search_path = ''. Granted only to supabase_auth_admin, never to logins.
--            SECURITY DEFINER, so supabase_auth_admin needs no right on business or staff and has none (0064,
--            PASSWORD HASH RULE).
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
  SELECT s.id_business, s.id INTO v_biz, v_staff FROM public.staff s JOIN public.business b ON b.id = s.id_business
   WHERE b.email = v_email AND s.is_admin AND b.closed_at IS NULL;
  v_claims := v_claims - 'id_business' - 'id_staff' - 'login_kind';
  IF v_staff IS NOT NULL AND NOT COALESCE(v_claims -> 'amr', '[]'::jsonb) @> '[{"method":"password"}]'
     AND COALESCE(event ->> 'authentication_method', '') <> 'password' THEN
    v_claims := v_claims || pg_catalog.jsonb_build_object('id_business', v_biz, 'id_staff', v_staff);
  END IF;
  RETURN pg_catalog.jsonb_set(event, '{claims}', v_claims);
END
$$;
ALTER FUNCTION public.custom_access_token_hook(jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.custom_access_token_hook(jsonb) FROM PUBLIC;
