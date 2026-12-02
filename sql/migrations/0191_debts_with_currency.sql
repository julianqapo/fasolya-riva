-- 0191_debts_with_currency
--
-- RUNS ON: cloud
-- WHAT:    list_my_debts gives each debt's currency as get_business does: code, symbol and decimal places, not the code
--          alone.
-- WHY:     The customer app reads the currency as code, symbol and decimal places. With the code alone it showed every
--          debt with no currency and with 0 decimals. Example: Riva puts 15,000 IQD on Sara's account and her bell says
--          "15,000" with no "IQD"; a place in US dollars puts $12.50 on it (kept as 1250 cents) and she is asked to
--          confirm "1,250".
-- SAFE:    A read of the customer's own debts only, as before; the currency's symbol and decimal places are already
--          shown to every visitor by get_business.
-- MATCHES: sql/rpc/list_my_debts.sql

-- sql/rpc/list_my_debts.sql
CREATE OR REPLACE FUNCTION public.list_my_debts()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid;
BEGIN
  v_me := public.fn_customer_login();
  RETURN COALESCE((
    SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', d.id, 'id_business', d.id_business, 'business_name', b.name,
             'id_reservation', t.id_reservation, 'amount', t.amount_in_base_currency,
             'still_owed', public.fn_bill_open_debt(t.id_business, t.id_reservation, t.id_business_customer),
             'currency', pg_catalog.jsonb_build_object('code', c.code, 'symbol', c.symbol, 'decimal_places', c.decimal_places), 'status', d.status, 'created_at', d.created_at, 'answered_at', d.answered_at)
             ORDER BY d.created_at DESC, d.id DESC)
      FROM public.debt_confirmation d
      JOIN public.reservation_transaction t ON t.id_business = d.id_business AND t.id = d.id_reservation_transaction
      JOIN public.business b ON b.id = d.id_business
      JOIN public.currency c ON c.id_business = d.id_business AND c.is_base
     WHERE d.id_customer = v_me AND d.created_at >= public.fn_rls_customer_since()), '[]'::jsonb);   -- only this account's (0082)
END
$$;
ALTER FUNCTION public.list_my_debts() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_my_debts() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_my_debts() TO authenticated;
