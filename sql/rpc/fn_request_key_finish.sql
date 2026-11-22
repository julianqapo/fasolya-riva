-- fn_request_key_finish(p_id_business bigint, p_request_key uuid, p_result jsonb) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   The last step of every [K] function: saves its result on the key's row, in the same
--            transaction, so a retry returns exactly the same answer (REQUEST KEY RULE).
-- INPUTS:    the business, the key, the result to keep
-- OUTPUT:    p_result, so the caller can end with RETURN fn_request_key_finish(...).
-- TABLES:    request_key (update)
-- LOCKS:     the key's row (this transaction inserted it, so it already holds it).
-- CHECKS:    none
-- CALLED BY: every function marked [K], at the end.
-- ACCESS:    internal. SET search_path = ''.
-- ERRORS:    none.

CREATE FUNCTION public.fn_request_key_finish(p_id_business bigint, p_request_key uuid, p_result jsonb)
RETURNS jsonb
LANGUAGE sql
SET search_path = ''
AS $$
  UPDATE public.request_key SET result = COALESCE(p_result, 'null'::jsonb)
   WHERE id_business = p_id_business AND request_key = p_request_key;
  SELECT p_result;
$$;
ALTER FUNCTION public.fn_request_key_finish(bigint, uuid, jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_request_key_finish(bigint, uuid, jsonb) FROM PUBLIC;
