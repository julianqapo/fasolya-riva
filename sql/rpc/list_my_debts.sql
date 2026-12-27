-- list_my_debts() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The customer's "My debts" (DEBT CONFIRMATION RULE): every debt a business put on their app account, with
--            its answer (pending / confirmed / denied) and what is still owed on that bill today (payments, forgiveness
--            and cancellations already taken off, BILL DEBT RULE). The only way a customer sees debts: they have no read
--            on the business's debt rows.
--            Only the current customer account's debts: an account opened again after deletion starts empty (0082).
--            Reversed/moved debt rows (id_reversed_transaction = t.id, e.g. fixed with correct_transaction) are excluded (0432).
-- INPUTS:    none
-- OUTPUT:    [{id, id_business, business_name, id_reservation, amount, still_owed, currency, status, created_at,
--            answered_at, pay_methods}], newest first; pay_methods (0319): the ways the place takes online payments now
--            ('zaincash', 'fastpay', 'qicard', switched on, its base currency the Iraqi dinar), so the app offers Pay on a
--            confirmed debt still owed (start_debt_payment, ONLINE PAYMENT GATEWAY RULE point 12); amounts in the business's base currency, as plain numbers (MONEY IS A NUMBER RULE), and currency
--            {code, symbol} as get_business gives it, so the app shows "15,000 IQD" and "$12.50" (0191)
-- TABLES:    debt_confirmation, reservation_transaction, business, currency, business_payment_gateway (read)
-- LOCKS:     none (a read)
-- CHECKS:    a customer login; only their own rows
-- CALLED BY: the customer app, "My debts"
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the customer is auth.uid().
-- ERRORS:    NO_PERMISSION, CUSTOMER_INACTIVE

CREATE FUNCTION public.list_my_debts()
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
             'currency', pg_catalog.jsonb_build_object('code', c.code, 'symbol', c.symbol), 'status', d.status, 'created_at', d.created_at, 'answered_at', d.answered_at,
             'pay_methods', CASE WHEN c.code = 'IQD' THEN (SELECT COALESCE(pg_catalog.jsonb_agg(g.provider ORDER BY g.provider DESC), '[]'::jsonb)
               FROM public.business_payment_gateway g WHERE g.id_business = d.id_business AND g.is_enabled) ELSE '[]'::jsonb END)
             ORDER BY d.created_at DESC, d.id DESC)
      FROM public.debt_confirmation d
      JOIN public.reservation_transaction t ON t.id_business = d.id_business AND t.id = d.id_reservation_transaction
      JOIN public.business b ON b.id = d.id_business
      JOIN public.currency c ON c.id_business = d.id_business AND c.is_base
     WHERE d.id_customer = v_me AND d.created_at >= public.fn_rls_customer_since()
       AND NOT EXISTS (SELECT 1 FROM public.reservation_transaction x
                        WHERE x.id_business = t.id_business AND x.id_reversed_transaction = t.id)), '[]'::jsonb);   -- only this account's (0082), active debts only (0432)
END
$$;
ALTER FUNCTION public.list_my_debts() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_my_debts() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_my_debts() TO authenticated;
