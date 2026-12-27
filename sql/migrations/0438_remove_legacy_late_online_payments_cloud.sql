-- 0438_remove_legacy_late_online_payments_cloud
--
-- RUNS ON: cloud
-- WHAT:    Migrates any remaining pre-0424 paid customer_online_payment rows with no reservation_transaction
--          onto reservation_transaction (type = 'overpayment' on cloud businesses, or clears taken_at on hybrid
--          businesses so their shop PC records them locally as 'overpayment'), then drops the legacy cloud RPCs
--          list_late_online_payments, list_late_online_payments_server, give_back_online_payment,
--          give_back_online_payment_server, fn_late_online_payments and fn_give_back_online_payment.
-- WHY:     Since 0424/0425/0426 every reservation money movement (including late online bill and debt payments
--          and their refunds) lives on reservation_transaction (type = 'overpayment', returned via
--          refund_overpayment). Removing the legacy add_take_money / cloud-relay path eliminates dead code and
--          keeps all reservation money on reservation_transaction (owner, 2026-12-27).
-- SAFE:    Migrates any stranded pre-0424 rows first before dropping the legacy functions; historical 'refunded'
--          rows in customer_online_payment remain valid (status CHECK unchanged).
-- MATCHES: sql/tables/customer_online_payment.sql; sql/rpc/finish_online_payment.sql;
--          sql/rpc/mark_online_payments_taken.sql; sql/rpc/approve_local_server.sql;
--          sql/INDEX.md; sql/RULES.md

DO $$
DECLARE
  p record;
  v_tx bigint;
  v_label text;
  v_cname text;
BEGIN
  -- Cloud-mode active businesses: convert any pre-0424 stranded paid online payment directly into an 'overpayment' row
  -- on reservation_transaction so it appears in list_overpaid_bills and is returned via refund_overpayment.
  FOR p IN
    SELECT cop.id_business, cop.id, cop.id_reservation, cop.id_business_customer, cop.amount, cop.id_currency,
           g.provider
      FROM public.customer_online_payment cop
      JOIN public.business b ON b.id = cop.id_business
      JOIN public.business_payment_gateway g ON g.id_business = cop.id_business AND g.id = cop.id_business_payment_gateway
      JOIN public.reservation r ON r.id_business = cop.id_business AND r.id = cop.id_reservation
     WHERE b.sync_type = 'cloud'
       AND b.closed_at IS NULL
       AND NOT COALESCE((SELECT bs.is_lockdown_mode FROM public.business_sync bs WHERE bs.id_business = b.id), false)
       AND cop.status = 'paid'
       AND cop.id_reservation_transaction IS NULL
     ORDER BY cop.id_business, cop.id
  LOOP
    v_cname := NULL;
    IF p.id_business_customer IS NOT NULL THEN
      SELECT bc.name INTO v_cname
        FROM public.business_customer bc
       WHERE bc.id_business = p.id_business AND bc.id = p.id_business_customer;
      CONTINUE WHEN NOT FOUND;
    END IF;
    v_label := CASE p.provider WHEN 'zaincash' THEN 'ZainCash' WHEN 'fastpay' THEN 'FastPay' WHEN 'qicard' THEN 'Qi Card' ELSE p.provider END;
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
      amount, amount_in_base_currency, id_staff, note)
    VALUES (p.id_business, p.id_reservation, p.id_currency, 1, 'overpayment', 'card', p.amount, 0, NULL,
      v_label || ' · online payment ' || p.id::text || COALESCE(' · ' || v_cname, ''))
    RETURNING id INTO v_tx;
    UPDATE public.customer_online_payment
       SET id_reservation_transaction = v_tx, updated_at = pg_catalog.now()
     WHERE id_business = p.id_business AND id = p.id;
  END LOOP;

  -- Hybrid-mode businesses: clear taken_at on any pre-0426 paid row that was marked taken without a transaction row so
  -- the shop PC picks it up again and records it locally on reservation_transaction (type = 'overpayment').
  UPDATE public.customer_online_payment cop
     SET taken_at = NULL, updated_at = pg_catalog.now()
    FROM public.business b
   WHERE b.id = cop.id_business
     AND b.sync_type = 'hybrid'
     AND cop.status = 'paid'
     AND cop.taken_at IS NOT NULL
     AND cop.id_reservation_transaction IS NULL;
END $$;

DROP FUNCTION IF EXISTS public.list_late_online_payments();
DROP FUNCTION IF EXISTS public.list_late_online_payments_server();
DROP FUNCTION IF EXISTS public.give_back_online_payment(uuid, bigint, boolean);
DROP FUNCTION IF EXISTS public.give_back_online_payment_server(uuid, bigint);
DROP FUNCTION IF EXISTS public.fn_late_online_payments(bigint);
DROP FUNCTION IF EXISTS public.fn_give_back_online_payment(bigint, bigint);
