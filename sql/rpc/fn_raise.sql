-- fn_raise(p_code text, p_message text, p_table text, p_id bigint) RETURNS void
--
-- RUNS ON:   both
-- PURPOSE:   The one way every function and trigger raises a business error: it RAISEs (so
--            Postgres undoes the whole action, WRITE-FLOW RULE) with ERRCODE check_violation and a
--            DETAIL JSON {code, table, id} (ERROR LAYERS RULE). One helper keeps the format the
--            same everywhere, so the server can always read the code and translate it.
-- INPUTS:    p_code     the fixed code, e.g. 'OVERPAY' (listed in ERROR LAYERS RULE)
--            p_message  English text for the developer, with the ids
--            p_table    the table the error is about, or NULL
--            p_id       that row's id, or NULL
-- OUTPUT:    never returns: it always raises.
-- TABLES:    none
-- LOCKS:     none (it writes nothing)
-- CHECKS:    none
-- CALLED BY: every function and trigger in sql/rpc and sql/triggers.
-- ACCESS:    internal (never granted). SET search_path = ''.
-- ERRORS:    raises p_code, always.

CREATE FUNCTION public.fn_raise(p_code text, p_message text, p_table text, p_id bigint)
RETURNS void
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  RAISE EXCEPTION USING
    MESSAGE = p_message,
    ERRCODE = 'check_violation',
    DETAIL  = pg_catalog.json_build_object('code', p_code, 'table', p_table, 'id', p_id)::text;
END
$$;
ALTER FUNCTION public.fn_raise(text, text, text, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_raise(text, text, text, bigint) FROM PUBLIC;
