-- 0344_online_payment_taken_for_good
--
-- RUNS ON: local
-- WHAT:    a new table, online_payment_taken (local only, never deleted): every customer online payment the shop PC took from
--          the cloud, with its answer. apply_online_payment and apply_online_debt_payment read it after the request key and
--          answer the first answer again, adding nothing; each payment they take, applied or not, gets its row.
-- WHY:     audit #7 (owner, 2026-12-15): the shop PC takes a paid payment, then tells the cloud "taken". When the internet
--          drops between the two and stays down more than 2 days, the request key that stopped a second take is gone
--          (cleanup_request_keys), and the cloud lists the payment again. Example: Ahmed owes 30,000 and pays 10,000 with
--          ZainCash; the shop PC takes it off his debt, the internet is down 3 days, the cloud lists it again, and his debt
--          showed 10,000 instead of 20,000. The same for a bill (pending-issues.md, accepted 2026-12-13, now fixed). Now the
--          payment is found here and taken once.
-- SAFE:    same inputs and answers; a payment taken before answers what it answered then, as the key did for 2 days. The
--          table starts empty: a payment taken before this update is still covered by its key for its 2 days.
-- MATCHES: sql/tables/online_payment_taken.sql, sql/rpc/apply_online_payment.sql, sql/rpc/apply_online_debt_payment.sql
-- TESTS:   sql_test/70_sync.sql (the key deleted, the same payment taken again), sql_test/attack/04_direct_writes_and_functions.sql

-- tables/online_payment_taken.sql
CREATE TABLE public.online_payment_taken (
  id                         bigserial   NOT NULL,
  id_business                bigint      NOT NULL,
  id_customer_online_payment bigint      NOT NULL,
  result                     jsonb       NOT NULL,
  created_at                 timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT online_payment_taken_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT online_payment_taken_key UNIQUE (id_business, id_customer_online_payment),
  CONSTRAINT online_payment_taken_id_check CHECK (id_customer_online_payment > 0),
  -- a business is never deleted
  CONSTRAINT online_payment_taken_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT
);

ALTER TABLE public.online_payment_taken ENABLE ROW LEVEL SECURITY;

-- rpc/apply_online_payment.sql
CREATE OR REPLACE FUNCTION public.apply_online_payment(p_id_business bigint, p_id_online_payment bigint, p_id_reservation bigint, p_amount numeric,
  p_id_currency bigint, p_provider text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_key uuid; v_prev jsonb; v_closed boolean; v_take jsonb; v_label text; v_res jsonb;
BEGIN
  IF p_id_online_payment IS NULL OR p_id_online_payment <= 0 OR p_id_reservation IS NULL OR p_id_currency IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the online payment, its bill and its currency', 'reservation', p_id_reservation);
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'an online payment is above 0', 'reservation', p_id_reservation);
  END IF;
  PERFORM public.fn_check_amount(p_amount, 'reservation', p_id_reservation);
  v_label := CASE p_provider WHEN 'zaincash' THEN 'ZainCash' WHEN 'fastpay' THEN 'FastPay' WHEN 'qicard' THEN 'Qi Card' END;
  IF v_label IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'zaincash, fastpay or qicard', 'reservation', p_id_reservation);
  END IF;
  PERFORM public.fn_block_on_lockdown(p_id_business);
  -- one key per cloud payment: taken twice, the second answer is the first
  v_key := pg_catalog.md5('customer_online_payment/' || p_id_online_payment::text)::uuid;
  v_prev := public.fn_request_key_begin(p_id_business, v_key, 'apply_online_payment', pg_catalog.jsonb_build_object(
    'r', p_id_reservation, 'a', p_amount, 'c', p_id_currency, 'p', p_provider));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  -- taken before, also after its key was deleted (2 days): the first answer again, nothing added (0344)
  SELECT result INTO v_prev FROM public.online_payment_taken
   WHERE id_business = p_id_business AND id_customer_online_payment = p_id_online_payment;
  IF FOUND THEN RETURN public.fn_request_key_finish(p_id_business, v_key, v_prev); END IF;

  SELECT is_discharged INTO v_closed FROM public.reservation WHERE id_business = p_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN
    v_res := pg_catalog.jsonb_build_object('applied', false, 'reason', 'not_found');
  ELSIF v_closed THEN
    v_res := pg_catalog.jsonb_build_object('applied', false, 'reason', 'closed');
  ELSE
    v_take := public.fn_take_payment(p_id_business, NULL, p_id_reservation, p_amount, p_id_currency, 'card', 0, NULL, 0, false,
      v_label || ' · online payment ' || p_id_online_payment::text, NULL);
    v_res := pg_catalog.jsonb_build_object('applied', true,
      'id_reservation_transaction', COALESCE((v_take ->> 'payment')::bigint, (v_take ->> 'tip')::bigint));
  END IF;
  INSERT INTO public.online_payment_taken (id_business, id_customer_online_payment, result)
  VALUES (p_id_business, p_id_online_payment, v_res);
  RETURN public.fn_request_key_finish(p_id_business, v_key, v_res);
END
$$;

-- rpc/apply_online_debt_payment.sql
CREATE OR REPLACE FUNCTION public.apply_online_debt_payment(p_id_business bigint, p_id_online_payment bigint, p_id_reservation bigint,
  p_id_business_customer bigint, p_amount numeric, p_id_currency bigint, p_provider text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_key uuid; v_prev jsonb; v_label text; v_tx bigint; v_res jsonb;
BEGIN
  IF p_id_online_payment IS NULL OR p_id_online_payment <= 0 OR p_id_reservation IS NULL OR p_id_business_customer IS NULL
     OR p_id_currency IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the online payment, its bill, its customer and its currency', 'reservation', p_id_reservation);
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'an online payment is above 0', 'reservation', p_id_reservation);
  END IF;
  PERFORM public.fn_check_amount(p_amount, 'reservation', p_id_reservation);
  v_label := CASE p_provider WHEN 'zaincash' THEN 'ZainCash' WHEN 'fastpay' THEN 'FastPay' WHEN 'qicard' THEN 'Qi Card' END;
  IF v_label IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'zaincash, fastpay or qicard', 'reservation', p_id_reservation);
  END IF;
  PERFORM public.fn_block_on_lockdown(p_id_business);
  -- one key per cloud payment, the same as apply_online_payment's: a payment is a bill's or a debt's, never both
  v_key := pg_catalog.md5('customer_online_payment/' || p_id_online_payment::text)::uuid;
  v_prev := public.fn_request_key_begin(p_id_business, v_key, 'apply_online_debt_payment', pg_catalog.jsonb_build_object(
    'r', p_id_reservation, 'bc', p_id_business_customer, 'a', p_amount, 'c', p_id_currency, 'p', p_provider));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  -- taken before, also after its key was deleted (2 days): the first answer again, nothing added (0344)
  SELECT result INTO v_prev FROM public.online_payment_taken
   WHERE id_business = p_id_business AND id_customer_online_payment = p_id_online_payment;
  IF FOUND THEN RETURN public.fn_request_key_finish(p_id_business, v_key, v_prev); END IF;
  v_tx := public.fn_take_online_debt_payment(p_id_business, p_id_reservation, p_id_business_customer, p_amount, p_id_currency,
    v_label || ' · online payment ' || p_id_online_payment::text);
  v_res := CASE WHEN v_tx IS NULL
    THEN pg_catalog.jsonb_build_object('applied', false, 'reason', 'not_owed')
    ELSE pg_catalog.jsonb_build_object('applied', true, 'id_reservation_transaction', v_tx) END;
  INSERT INTO public.online_payment_taken (id_business, id_customer_online_payment, result)
  VALUES (p_id_business, p_id_online_payment, v_res);
  RETURN public.fn_request_key_finish(p_id_business, v_key, v_res);
END
$$;
