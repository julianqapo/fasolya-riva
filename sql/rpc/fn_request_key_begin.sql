-- fn_request_key_begin(p_id_business bigint, p_request_key uuid, p_function text, p_inputs jsonb)
--   RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   The first step of every function that adds rows (REQUEST KEY RULE): records the tap's
--            random key. A key seen before means "Try again" after a lost reply: the function must
--            save nothing and return the first result.
-- INPUTS:    p_id_business  the business (from the login)
--            p_request_key  the random key the app made for this tap (required)
--            p_function     the calling function's name
--            p_inputs       the calling function's other inputs, to spot a key reused with other values
-- OUTPUT:    NULL = a new tap, go on; otherwise the first try's result (the caller returns it).
-- TABLES:    request_key (insert, read)
-- LOCKS:     the UNIQUE (id_business, request_key) index: a retry that arrives while the first try
--            still runs waits on it, then finds the key (first committed) or inserts (first failed).
-- CHECKS:    a key is given (REQUEST_KEY_MISSING); an old key matches the function and inputs
--            (REQUEST_KEY_REUSED).
-- CALLED BY: every function marked [K], right after its login step.
-- ACCESS:    internal. SET search_path = ''.
-- ERRORS:    REQUEST_KEY_MISSING, REQUEST_KEY_REUSED.

CREATE FUNCTION public.fn_request_key_begin(p_id_business bigint, p_request_key uuid, p_function text, p_inputs jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_hash text := pg_catalog.md5(COALESCE(p_inputs, '{}'::jsonb)::text);
  v_row  public.request_key%ROWTYPE;
BEGIN
  IF p_request_key IS NULL THEN
    PERFORM public.fn_raise('REQUEST_KEY_MISSING', 'a request key is required', NULL, NULL);
  END IF;
  INSERT INTO public.request_key (id_business, request_key, function_name, inputs_hash)
  VALUES (p_id_business, p_request_key, p_function, v_hash)
  ON CONFLICT (id_business, request_key) DO NOTHING;
  IF FOUND THEN
    RETURN NULL;
  END IF;
  SELECT * INTO v_row FROM public.request_key WHERE id_business = p_id_business AND request_key = p_request_key;
  IF v_row.function_name <> p_function OR v_row.inputs_hash <> v_hash THEN
    PERFORM public.fn_raise('REQUEST_KEY_REUSED', 'this request key was already used for another action', 'request_key', v_row.id);
  END IF;
  RETURN COALESCE(v_row.result, 'null'::jsonb);
END
$$;
ALTER FUNCTION public.fn_request_key_begin(bigint, uuid, text, jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_request_key_begin(bigint, uuid, text, jsonb) FROM PUBLIC;
