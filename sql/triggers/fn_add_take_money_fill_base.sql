-- fn_add_take_money_fill_base() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  Sets a new add_take_money row's rate (today's, fn_current_rate) and base amount; the app never sends them.
-- KIND:     COMPUTE
-- ATTACHED: trg_add_take_money_fill_base BEFORE INSERT ON add_take_money FOR EACH ROW WHEN (NEW.id_reversed_transaction IS NULL)
-- TABLES:   business (lock), exchange_rate (read)
-- LOCKS:    the business row FOR KEY SHARE; the rate FOR SHARE
-- ERRORS:   NOT_FOUND, RATE_MISSING, INVALID_VALUE (amount converts to 0 in base currency, 0421), NUMBER_TOO_BIG (an amount above 10^15, NUMBER LIMIT RULE, 0144).

CREATE FUNCTION public.fn_add_take_money_fill_base()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_base numeric;
BEGIN
  PERFORM 1 FROM public.business WHERE id = NEW.id_business FOR KEY SHARE;
  PERFORM public.fn_check_amount(NEW.amount, 'add_take_money', NULL);   -- NUMBER LIMIT RULE (0144), before any arithmetic on it
  NEW.exchange_rate := public.fn_current_rate(NEW.id_business, NEW.id_currency);
  v_base := public.fn_to_base(NEW.amount, NEW.exchange_rate);
  PERFORM public.fn_check_amount(v_base, 'add_take_money', NULL);       -- NUMBER LIMIT RULE (0433), before NUMERIC(19,3) assignment
  IF NEW.amount <> 0 AND v_base = 0 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'this amount is too small to convert to the base currency', 'add_take_money', NULL);
  END IF;
  NEW.amount_in_base_currency := v_base;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_add_take_money_fill_base() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_add_take_money_fill_base() FROM PUBLIC;

CREATE TRIGGER trg_add_take_money_fill_base BEFORE INSERT ON public.add_take_money
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (NEW.id_reversed_transaction IS NULL)) EXECUTE FUNCTION public.fn_add_take_money_fill_base();
