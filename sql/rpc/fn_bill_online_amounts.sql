-- fn_bill_online_amounts(p_id_business bigint, p_id_reservation bigint, p_id_customer uuid) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   ONLINE PAYMENT GATEWAY RULE point 7 (0339): the one place that works out what a seated customer can pay online
--            on a bill, so the Pay online window (get_my_bill) shows exactly what start_online_payment then charges.
--            pending: the tries on their way to this bill, anyone's: on the provider's page (pending and holding the bill,
--            fn_online_payment_holds), or on a hybrid business paid but not in the cloud's bill yet (not taken by the shop PC,
--            or taken but their payment row not synced back: 0338). left: the bill's final_total less what it shows paid
--            and less pending, never below 0. mine: my dishes with my share of the discount (as my_total), less what I paid or
--            am paying online on it, at most left. Both exact, then down to the provider's step, the one rounding an online
--            payment has (fn_online_payment_step, 0342: whole dinars for ZainCash, FastPay and Qi Card): the step of the
--            business's ways switched on (they all charge the base currency, so one step), or none (the database's 0.001).
--            shortcut: one step for every way switched on; when ways with different steps are switched on together, return
--            the amounts per way.
--            Why exact before the step (0342): each dish was rounded to a whole number first, so mine drifted from the bill.
--            Example: in a USD business a $3.50 coffee and a $2.50 tea made 4 + 3 = $7 of a $6 bill.
--            Why one place: the window worked its numbers out on the phone, without the others' pending payments, so Ali
--            read "Pay full: 40,000" and was charged 25,000 (Sara's 15,000 was pending). Example: 40,000 owed, Sara paying
--            15,000: pending 15,000, left 25,000, and Ali's window says so before he taps.
-- INPUTS:    the business, the bill, the customer (from the caller's login: start_online_payment, get_my_bill)
-- OUTPUT:    {"pending", "left", "mine"}
-- TABLES:    reservation, reservation_order, customer_online_payment, reservation_transaction, business,
--            business_payment_gateway (read)
-- LOCKS:     none (a read): start_online_payment holds the business lock and the bill (FOR UPDATE) before it asks
-- CHECKS:    none: its callers check the login and that the customer sits at the bill
-- CALLED BY: start_online_payment, get_my_bill
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    none

CREATE FUNCTION public.fn_bill_online_amounts(p_id_business bigint, p_id_reservation bigint, p_id_customer uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $$
DECLARE v_mode text; r record; v_pending numeric; v_left numeric; v_mine numeric; v_step numeric;
BEGIN
  SELECT sync_type INTO v_mode FROM public.business WHERE id = p_id_business;
  SELECT final_total, total, paid INTO r FROM public.reservation WHERE id_business = p_id_business AND id = p_id_reservation;
  SELECT COALESCE(SUM(p.amount), 0) INTO v_pending FROM public.customer_online_payment p
   WHERE p.id_business = p_id_business AND p.id_reservation = p_id_reservation
     AND ((p.status = 'pending' AND public.fn_online_payment_holds(p.provider_ref, p.created_at))
       -- not taken by the shop PC and not on a bill: a payment the cloud already put on its bill before the move to the shop PC
       -- has its row, is never listed for the PC (list_online_payments), and must not count forever
       OR (v_mode = 'hybrid' AND p.status = 'paid' AND p.taken_at IS NULL AND p.id_reservation_transaction IS NULL)
       OR (v_mode = 'hybrid' AND p.status = 'paid' AND p.id_reservation_transaction IS NOT NULL
           AND NOT EXISTS (SELECT 1 FROM public.reservation_transaction t
                            WHERE t.id_business = p.id_business AND t.id = p.id_reservation_transaction)));
  SELECT COALESCE(MAX(public.fn_online_payment_step(g.provider)), 0.001) INTO v_step FROM public.business_payment_gateway g
   WHERE g.id_business = p_id_business AND g.is_enabled;
  v_left := GREATEST(pg_catalog.floor((r.final_total - r.paid - v_pending) / v_step) * v_step, 0);
  -- my dishes with my share of the discount, as get_my_bill's my_total, less what I already paid or am paying online
  SELECT CASE WHEN r.total > 0 THEN pg_catalog.round(COALESCE(SUM(o.quantity * o.price_sell), 0) * r.final_total / r.total, 3)
              ELSE COALESCE(SUM(o.quantity * o.price_sell), 0) END INTO v_mine
    FROM public.reservation_order o
   WHERE o.id_business = p_id_business AND o.id_reservation = p_id_reservation AND NOT o.is_deleted AND o.id_customer = p_id_customer;
  v_mine := v_mine - (SELECT COALESCE(SUM(amount), 0) FROM public.customer_online_payment
    WHERE id_business = p_id_business AND id_reservation = p_id_reservation AND id_customer = p_id_customer
      AND (status = 'paid' OR (status = 'pending' AND public.fn_online_payment_holds(provider_ref, created_at))));
  RETURN pg_catalog.jsonb_build_object('pending', v_pending, 'left', v_left,
    'mine', GREATEST(LEAST(pg_catalog.floor(v_mine / v_step) * v_step, v_left), 0));
END
$$;
ALTER FUNCTION public.fn_bill_online_amounts(bigint, bigint, uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_bill_online_amounts(bigint, bigint, uuid) FROM PUBLIC;
