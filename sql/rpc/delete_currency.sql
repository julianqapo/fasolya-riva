-- delete_currency(p_id_currency bigint) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   The owner deletes a currency nothing uses (never the base). Its all-zero summary rows go with it.
-- INPUTS:    the currency
-- OUTPUT:    {"id": the row}
-- TABLES:    currency (delete), the money tables (read), log
-- LOCKS:     business lock and staff row; the changed row FOR UPDATE
-- CHECKS:    owner only; currency in this business (NOT_FOUND); not the base (BASE_CURRENCY_DELETE, checked first, 0194; the table's trigger holds it too); no money row,
--            invoice, rate or snapshot uses it and its totals are 0 (CURRENCY_IN_USE)
-- CALLED BY: currency settings
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, BASE_CURRENCY_DELETE, CURRENCY_IN_USE

CREATE FUNCTION public.delete_currency(p_id_currency bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);

  PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = p_id_currency FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('currency %s not found', p_id_currency), 'currency', p_id_currency); END IF;
  -- the base first (0194): it always has a rate once a second currency exists, so the "in use" check below answered for it
  -- with "stop offering it instead", which the owner cannot do with the base either
  IF (SELECT is_base FROM public.currency WHERE id_business = l.o_id_business AND id = p_id_currency) THEN
    PERFORM public.fn_raise('BASE_CURRENCY_DELETE', 'the base currency cannot be deleted', 'currency', p_id_currency);
  END IF;
  IF EXISTS (SELECT 1 FROM public.reservation_transaction WHERE id_business = l.o_id_business AND id_currency = p_id_currency)
  OR EXISTS (SELECT 1 FROM public.invoice_transaction WHERE id_business = l.o_id_business AND id_currency = p_id_currency)
  OR EXISTS (SELECT 1 FROM public.expenditure WHERE id_business = l.o_id_business AND id_currency = p_id_currency)
  OR EXISTS (SELECT 1 FROM public.add_take_money WHERE id_business = l.o_id_business AND id_currency = p_id_currency)
  OR EXISTS (SELECT 1 FROM public.invoice WHERE id_business = l.o_id_business AND id_currency = p_id_currency)
  OR EXISTS (SELECT 1 FROM public.monthly_business_summary_snapshot WHERE id_business = l.o_id_business AND id_currency = p_id_currency)
  OR EXISTS (SELECT 1 FROM public.exchange_rate WHERE id_business = l.o_id_business AND p_id_currency IN (id_currency_from, id_currency_to)) THEN
    PERFORM public.fn_raise('CURRENCY_IN_USE', 'this currency is used; stop offering it instead', 'currency', p_id_currency);
  END IF;
  DELETE FROM public.currency WHERE id_business = l.o_id_business AND id = p_id_currency;
  v_id := p_id_currency;
  PERFORM public.fn_log(l.o_id_business, 'currency', v_id, 'delete', '{}'::jsonb, l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.delete_currency(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.delete_currency(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.delete_currency(bigint) TO authenticated;
