-- set_my_language(p_language text) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   The logged-in staff member chooses their app language; it follows them to any device (0198). Why: staff
--            share tablets. Example: Ahmad leaves the bar tablet in Arabic; Hevi signs in and gets her Kurdish.
-- INPUTS:    the language: 'en', 'ar', 'syr' or 'ku'
-- OUTPUT:    {"id": the row}
-- TABLES:    staff (update), log
-- LOCKS:     own staff row (one UPDATE; nothing read decides it)
-- CHECKS:    permission 'any active staff member'; one of the four languages (INVALID_VALUE; the table's
--            staff_language_check holds the same)
-- CALLED BY: the staff app, on every change of language (AccountChoices, apps/staff/app/session.tsx:
--            authService.saveLanguage)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff from the login, never from inputs (RPC ONLY RULE).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, INVALID_VALUE

CREATE FUNCTION public.set_my_language(p_language text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_id bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL);

  IF p_language IS NULL OR p_language NOT IN ('en', 'ar', 'syr', 'ku') THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose en, ar, syr or ku', 'staff', l.o_id_staff);
  END IF;
  UPDATE public.staff SET language = p_language WHERE id_business = l.o_id_business AND id = l.o_id_staff;
  v_id := l.o_id_staff;
  PERFORM public.fn_log(l.o_id_business, 'staff', v_id, 'update', pg_catalog.jsonb_build_object('language', p_language), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.set_my_language(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_my_language(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_my_language(text) TO authenticated;
