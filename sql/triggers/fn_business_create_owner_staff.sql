-- fn_business_create_owner_staff() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  At sign-up, creates the owner's staff row: is_admin = true, no username yet (BUSINESS
--           REGISTRATION RULE 1a). The only place is_admin is ever set to true.
-- KIND:     COMPUTE
-- ATTACHED: trg_business_create_owner_staff AFTER INSERT ON business FOR EACH ROW
-- TABLES:   staff (insert)
-- LOCKS:    none (a new business has no other row)
-- ERRORS:   none of its own.

CREATE FUNCTION public.fn_business_create_owner_staff()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.staff (id_business, username, password_hash, is_admin, is_active, is_deleted)
  VALUES (NEW.id, NULL, NULL, true, true, false);
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_business_create_owner_staff() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_business_create_owner_staff() FROM PUBLIC;

CREATE TRIGGER trg_business_create_owner_staff AFTER INSERT ON public.business
  FOR EACH ROW EXECUTE FUNCTION public.fn_business_create_owner_staff();
