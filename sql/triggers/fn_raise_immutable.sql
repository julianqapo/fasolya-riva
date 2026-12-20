-- fn_raise_immutable() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  Refuses every UPDATE and DELETE on the append-only tables. A mistake is undone by a new
--           reversal row, never by editing history (Ledger immutability guards).
-- KIND:     GUARD
-- ATTACHED: trg_<table>_immutable BEFORE UPDATE OR DELETE FOR EACH ROW on reservation_transaction,
--           invoice_transaction, product_finish_movement, add_take_money, expenditure, log,
--           product_price_history, exchange_rate_history, order_status; and on the cloud only admin_action (its trigger
--           is created with its table, 0378: the list below runs on both servers). (business_subscription had it from 0114 until
--           0121, which gave it fn_business_subscription_reversal_only: a lost chargeback may mark a month reversed.)
-- TABLES:   none
-- LOCKS:    none
-- ERRORS:   APPEND_ONLY, always.

CREATE FUNCTION public.fn_raise_immutable()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.fn_raise('APPEND_ONLY',
    pg_catalog.format('%s is append-only: %s is not allowed. Insert a reversal row instead.', TG_TABLE_NAME, TG_OP),
    TG_TABLE_NAME, NULL);
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_raise_immutable() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_raise_immutable() FROM PUBLIC;

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['reservation_transaction','invoice_transaction','product_finish_movement',
    'add_take_money','expenditure','log','product_price_history','exchange_rate_history','order_status'] LOOP
    EXECUTE pg_catalog.format('CREATE TRIGGER trg_%1$s_immutable BEFORE UPDATE OR DELETE ON public.%1$I
      FOR EACH ROW EXECUTE FUNCTION public.fn_raise_immutable()', t);
  END LOOP;
END $$;
