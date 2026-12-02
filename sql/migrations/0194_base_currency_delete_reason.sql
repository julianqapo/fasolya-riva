-- 0194_base_currency_delete_reason
--
-- RUNS ON: both
-- WHAT:    delete_currency checks whether the currency is the base before whether it is in use, so deleting the base
--          answers BASE_CURRENCY_DELETE ("The base currency cannot be deleted"), as its header says.
-- WHY:     CLEAR ERRORS: the base always has an exchange rate once a second currency exists, so the "in use" check ran first
--          and answered "this currency is used; stop offering it instead", which the owner cannot do with the base either.
--          It was refused all the same (the table's trigger also refuses it). Example: no screen offers Delete on the base
--          today; a future one would have told the owner to stop offering their base currency.
-- SAFE:    Only the reason of a refusal changes; nothing that was allowed is refused, nothing refused is allowed.
-- MATCHES: sql/rpc/delete_currency.sql

-- sql/rpc/delete_currency.sql
CREATE OR REPLACE FUNCTION public.delete_currency(p_id_currency bigint)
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
