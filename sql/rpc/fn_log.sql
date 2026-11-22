-- fn_log(p_id_business bigint, p_table text, p_record_id bigint, p_action public.log_action,
--        p_details jsonb, p_id_staff bigint, p_id_customer uuid) RETURNS void
--
-- RUNS ON:   both
-- PURPOSE:   Writes one row of the change history (log), the audit trail the owner sees. Every
--            staff function calls it once per action.
-- INPUTS:    the business, the table and row changed, the action, the details
--            ({field: {old_value, new_value}} or {field: value}), and who acted (staff, customer, or
--            neither = the system). Never a customer's phone or address in the details.
-- OUTPUT:    nothing.
-- TABLES:    log (insert)
-- LOCKS:     none (an insert that depends on nothing)
-- CHECKS:    none beyond the table's CHECKs (one actor at most).
-- CALLED BY: every write function; the nightly recount.
-- ACCESS:    internal. SET search_path = ''.
-- ERRORS:    none of its own.

CREATE FUNCTION public.fn_log(p_id_business bigint, p_table text, p_record_id bigint,
  p_action public.log_action, p_details jsonb, p_id_staff bigint, p_id_customer uuid)
RETURNS void
LANGUAGE sql
SET search_path = ''
AS $$
  INSERT INTO public.log (id_business, table_name, record_id, action, details, id_staff, id_customer)
  VALUES (p_id_business, p_table, p_record_id, p_action, COALESCE(p_details, '{}'::jsonb), p_id_staff, p_id_customer)
$$;
ALTER FUNCTION public.fn_log(bigint, text, bigint, public.log_action, jsonb, bigint, uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_log(bigint, text, bigint, public.log_action, jsonb, bigint, uuid) FROM PUBLIC;
