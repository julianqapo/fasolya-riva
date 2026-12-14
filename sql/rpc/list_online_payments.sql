-- list_online_payments() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   ONLINE PAYMENT GATEWAY RULE point 7 (0300): a hybrid business's online payments reach its shop PC. A customer
--            pays on the cloud (start_online_payment, finish_online_payment), but a hybrid business's bill lives on its shop
--            PC, so the cloud cannot put the payment on it. The business's active shop PC asks for the paid payments it has
--            not taken yet, puts each on its own bill as a card payment (apply_online_payment), then tells the cloud it took
--            them (mark_online_payments_taken). Example: Riva (hybrid); Sara pays 18,000 IQD with ZainCash at table 4; within
--            20 seconds the cashier's tablet shows it paid.
--            A business that works on the cloud gets an empty list: the cloud put its payments on its bills itself.
-- INPUTS:    none (the business from the login)
-- OUTPUT:    [{"id": the payment, "id_reservation": the bill, "amount", "id_currency", "provider": 'zaincash' | 'fastpay' |
--            'qicard', "id_business_customer": empty for a bill's payment, else the customer whose debt it pays (0319: the shop
--            PC puts it on that debt, apply_online_debt_payment)}], oldest paid first, at most 200
-- TABLES:    customer_online_payment, business_payment_gateway, business (read), business_sync (read, through fn_server_login)
-- LOCKS:     the business lock (fn_server_login)
-- CHECKS:    the business's active local server (NO_PERMISSION, SERVER_REPLACED)
-- CALLED BY: the shop PC program (shop-pc/server/src/cloud/online-payments.ts), with its device token
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business from the login, never from
--            inputs (RPC ONLY RULE). Refuses every login that is not the business's active local server. Reads only.
-- ERRORS:    NO_PERMISSION, SERVER_REPLACED

CREATE FUNCTION public.list_online_payments()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login(); v jsonb;
BEGIN
  IF (SELECT sync_type FROM public.business WHERE id = v_biz) <> 'hybrid' THEN
    RETURN '[]'::jsonb;
  END IF;
  SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', x.id, 'id_reservation', x.id_reservation,
           'amount', x.amount, 'id_currency', x.id_currency, 'provider', x.provider, 'id_business_customer', x.id_business_customer)
           ORDER BY x.paid_at, x.id), '[]'::jsonb) INTO v
    FROM (SELECT p.id, p.id_reservation, p.amount, p.id_currency, g.provider, p.paid_at, p.id_business_customer
            FROM public.customer_online_payment p
            JOIN public.business_payment_gateway g ON g.id_business = p.id_business AND g.id = p.id_business_payment_gateway
           WHERE p.id_business = v_biz AND p.status = 'paid' AND p.id_reservation_transaction IS NULL AND p.taken_at IS NULL
           ORDER BY p.paid_at, p.id LIMIT 200) x;
  RETURN v;
END
$$;
ALTER FUNCTION public.list_online_payments() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_online_payments() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_online_payments() TO authenticated;
