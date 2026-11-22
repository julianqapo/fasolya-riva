-- add_currency(p_code text, p_symbol text, p_decimal_places integer) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   The owner adds another currency the business accepts (never a second base). Its drawer row and
--            supplier summary rows are made by trigger. It needs a rate before it can be used.
-- INPUTS:    ISO code (3 capital letters), symbol, decimal places (0–4)
-- OUTPUT:    {"id": the row}
-- TABLES:    currency (insert), log
-- LOCKS:     business lock and staff row
-- CHECKS:    owner only; a 3-letter code, a symbol, 0–4 decimals (INVALID_VALUE); not already a currency of the business (INVALID_VALUE)
-- CALLED BY: currency settings
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, INVALID_VALUE

CREATE FUNCTION public.add_currency(p_code text, p_symbol text, p_decimal_places integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);

  IF COALESCE(p_code, '') !~ '^[A-Z]{3}$' OR pg_catalog.btrim(COALESCE(p_symbol, '')) = '' OR p_decimal_places NOT BETWEEN 0 AND 4
     OR EXISTS (SELECT 1 FROM public.currency WHERE id_business = l.o_id_business AND code = p_code) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a new 3-letter code, a symbol and 0 to 4 decimal places', 'currency', NULL);
  END IF;
  INSERT INTO public.currency (id_business, code, symbol, decimal_places) VALUES (l.o_id_business, p_code, p_symbol, p_decimal_places)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'currency', v_id, 'insert', pg_catalog.jsonb_build_object('code', p_code, 'decimal_places', p_decimal_places), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.add_currency(text, text, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.add_currency(text, text, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.add_currency(text, text, integer) TO authenticated;
