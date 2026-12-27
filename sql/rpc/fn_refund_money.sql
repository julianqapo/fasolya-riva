-- fn_refund_money(p_id_business bigint, p_id_staff bigint, p_id_reservation bigint, p_base numeric,
--   p_method public.payment_method, p_id_currency bigint, p_note text) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   REFUND CURRENCY RULE (owner, 2026-12-09, 0276): saves money handed back to a customer as one 'refund' row in the
--            currency staff chose, any active currency of the business: p_base worth of it, at the owner's rate. In another
--            currency it is the smallest amount in steps of 0.01 (CENT STEP RULE) worth at least p_base, and the bill counts
--            exactly p_base (app.refund_base, read by trg_reservation_transaction_fill_base). Why: the money went back only in
--            the base currency, whatever was in the drawer. Example: 5,000 IQD back at 1,310 in dollars is $3.82 out of the
--            dollar drawer, and the bill counts exactly 5,000.
-- INPUTS:    the business and staff (from the caller's login), the bill, what goes back (base currency, above 0), how it goes
--            back, the currency (NULL = the base currency: only an app one version back sends none, Going back), a note
-- OUTPUT:    {"amount": what is handed over in that currency, "id_currency": that currency}
-- TABLES:    currency (read: active), reservation_transaction (insert)
-- LOCKS:     the caller already holds the bill FOR UPDATE
-- CHECKS:    an active currency of this business (NOT_FOUND); a rate set for it (RATE_MISSING, fn_current_rate); cash only
--            while that drawer holds it (INSUFFICIENT_FUNDS, by trigger)
-- CALLED BY: fn_money_back (refund_bill, return_items, correct_transaction), close_bill (paid above the total)
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    NOT_FOUND, RATE_MISSING, INSUFFICIENT_FUNDS (by trigger), NUMBER_TOO_BIG (by trigger)

CREATE FUNCTION public.fn_refund_money(p_id_business bigint, p_id_staff bigint, p_id_reservation bigint, p_base numeric,
  p_method public.payment_method, p_id_currency bigint, p_note text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v_cur bigint; v_base boolean; v_rate numeric; v_amount numeric;
BEGIN
  SELECT id, is_base INTO v_cur, v_base FROM public.currency
   WHERE id_business = p_id_business AND is_active AND (id = p_id_currency OR p_id_currency IS NULL AND is_base);
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('currency %s not found', p_id_currency), 'currency', p_id_currency);
  END IF;
  -- in another currency: the smallest amount in steps of 0.01 worth at least p_base (CENT STEP RULE, 0418, 0420: exact
  -- target / rate rounded to 8 decimals so 15-decimal rate rounding never adds a cent and strong-base refunds in weak
  -- currencies never underpay; step down by 0.01 when fn_to_base overshoots p_base and one cent less already rounds to p_base;
  -- 0430: a 1:1 currency (rate = 1) keeps exact p_base, matching fn_take_payment and fill_base which skip snapping at rate = 1)
  IF v_base THEN
    v_amount := p_base;
  ELSE
    v_rate := public.fn_current_rate(p_id_business, v_cur);
    IF v_rate = 1 THEN
      v_amount := p_base;
    ELSE
      v_amount := GREATEST(pg_catalog.ceil(pg_catalog.round(p_base / v_rate, 8) * 100) / 100, 0.01);
      WHILE public.fn_to_base(v_amount, v_rate) < p_base LOOP v_amount := v_amount + 0.01; END LOOP;
      WHILE v_amount > 0.01 AND public.fn_to_base(v_amount, v_rate) > p_base
            AND public.fn_to_base(v_amount - 0.01, v_rate) >= p_base LOOP
        v_amount := v_amount - 0.01;
      END LOOP;
    END IF;
  END IF;
  PERFORM pg_catalog.set_config('app.refund_base', p_base::text, true);
  INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method, amount,
    amount_in_base_currency, id_staff, note)
  VALUES (p_id_business, p_id_reservation, v_cur, 1, 'refund', p_method, -v_amount, 0, p_id_staff, p_note);
  PERFORM pg_catalog.set_config('app.refund_base', '', true);
  RETURN pg_catalog.jsonb_build_object('amount', v_amount, 'id_currency', v_cur);
END
$$;
ALTER FUNCTION public.fn_refund_money(bigint, bigint, bigint, numeric, public.payment_method, bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_refund_money(bigint, bigint, bigint, numeric, public.payment_method, bigint, text) FROM PUBLIC;
