-- fn_has_permission(p_id_business bigint, p_id_staff bigint, p_code text) RETURNS boolean
--
-- RUNS ON:   both
-- PURPOSE:   True when the staff member is the owner or holds the permission switched on. Used for a second
--            permission inside an action (e.g. a write-off while closing a bill, WRITE-OFF PERMISSION RULE).
-- INPUTS:    the business and staff member (from fn_staff_login) and the permission code
-- OUTPUT:    true or false
-- TABLES:    staff, access_permission, access_list (read)
-- LOCKS:     none (fn_staff_login already holds the staff row FOR SHARE)
-- CHECKS:    none
-- CALLED BY: close_bill, correct_transaction
-- ACCESS:    internal, never granted. SET search_path = ''. 
-- ERRORS:    none

CREATE FUNCTION public.fn_has_permission(p_id_business bigint, p_id_staff bigint, p_code text)
RETURNS boolean
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT EXISTS (SELECT 1 FROM public.staff s WHERE s.id_business = p_id_business AND s.id = p_id_staff AND s.is_admin)
      OR EXISTS (SELECT 1 FROM public.access_permission ap JOIN public.access_list al ON al.id = ap.id_access_list
                  WHERE ap.id_business = p_id_business AND ap.id_staff = p_id_staff AND al.code = p_code AND ap.is_active)
$$;
ALTER FUNCTION public.fn_has_permission(bigint, bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_has_permission(bigint, bigint, text) FROM PUBLIC;
