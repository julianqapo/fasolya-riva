-- update_currency(p_id_currency bigint, p_code text, p_symbol text, p_decimal_places integer, p_is_active boolean) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   The owner corrects a currency's code or decimal places (only while no money row uses it, BASE CURRENCY
--            CHANGE RULE and trg_currency_lock_fields), changes its symbol, or stops offering it. The base currency
--            is always offered.
-- INPUTS:    the currency; code, symbol, decimal places, offered
-- OUTPUT:    {"id": the row}
-- TABLES:    currency (update), log
-- LOCKS:     business lock and staff row; the changed row FOR UPDATE
-- CHECKS:    owner only; currency in this business (NOT_FOUND); valid values (INVALID_VALUE); the base stays active (INVALID_VALUE);
--            CURRENCY_LOCKED (by trigger)
-- CALLED BY: currency settings
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, INVALID_VALUE, CURRENCY_LOCKED

CREATE FUNCTION public.update_currency(p_id_currency bigint, p_code text, p_symbol text, p_decimal_places integer, p_is_active boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);

  SELECT pg_catalog.to_jsonb(c) INTO v_old FROM public.currency c WHERE c.id_business = l.o_id_business AND c.id = p_id_currency FOR UPDATE;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('currency %s not found', p_id_currency), 'currency', p_id_currency); END IF;
  IF COALESCE(p_code, '') !~ '^[A-Z]{3}$' OR pg_catalog.btrim(COALESCE(p_symbol, '')) = '' OR p_decimal_places NOT BETWEEN 0 AND 4
     OR ((v_old ->> 'is_base')::boolean AND NOT COALESCE(p_is_active, true))
     OR EXISTS (SELECT 1 FROM public.currency WHERE id_business = l.o_id_business AND code = p_code AND id <> p_id_currency) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'check the code, symbol and decimals; the base currency is always offered', 'currency', p_id_currency);
  END IF;
  UPDATE public.currency SET code = p_code, symbol = p_symbol, decimal_places = p_decimal_places, is_active = COALESCE(p_is_active, is_active)
   WHERE id_business = l.o_id_business AND id = p_id_currency;
  v_id := p_id_currency;
  PERFORM public.fn_log(l.o_id_business, 'currency', v_id, 'update', pg_catalog.jsonb_build_object('old_value', v_old, 'code', p_code, 'decimal_places', p_decimal_places), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.update_currency(bigint, text, text, integer, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.update_currency(bigint, text, text, integer, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_currency(bigint, text, text, integer, boolean) TO authenticated;
