-- 0035_staff_never_use_supabase_auth
--
-- RUNS ON: cloud
-- WHAT:    custom_access_token_hook gives staff claims only to the owner (business.email). The branch that turned an
--          email {username}@{organization_slug}.invalid into that staff member's claims is removed.
-- WHY:     LOCAL LOGIN RULE (owner's decision, 2026-11-22): staff always log in through the server, in both modes, and
--          never have a Supabase Auth account; only customers and the owner use Supabase Auth. The branch was the
--          only way a Supabase account could become a staff login. Example: someone who managed to register
--          waiter@riva.invalid in Supabase Auth would have been Riva's waiter on the cloud.
-- MATCHES: sql/rpc/custom_access_token_hook.sql

CREATE OR REPLACE FUNCTION public.custom_access_token_hook(event jsonb)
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
  IF v_staff IS NOT NULL THEN
    v_claims := v_claims || pg_catalog.jsonb_build_object('id_business', v_biz, 'id_staff', v_staff);
  END IF;
  RETURN pg_catalog.jsonb_set(event, '{claims}', v_claims);
END
$$;
