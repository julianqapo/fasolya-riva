-- 0302_payment_sweep
--
-- RUNS ON: cloud
-- WHAT:    ONLINE PAYMENT GATEWAY RULE point 9, the payment sweep: every minute (pg_cron) wake_payment_sweep wakes the
--          payment-sweep cloud function when a customer's online payment has waited 1 to 60 minutes without an answer
--          (list_waiting_online_payments); it asks the provider and records only "paid" (finish_online_payment). And point 6:
--          finish_online_payment notes each payment with its own provider and try ("Qi Card · online payment 812"), as the
--          shop PC already does (0301), instead of "ZainCash" for every one. An index keeps the every-minute look quick.
-- WHY:     A try was asked about only when the customer's phone came back from the provider's page; a phone that never came
--          back left a paid try pending, and after 15 minutes the bill asked for the money again. Example: Sara pays 40,000 IQD
--          with Qi Card at table 4 and loses signal on Qi Card's page; the cashier then takes 40,000 cash from her friend
--          (owner, 2026-12-13: fix "a customer who pays but doesn't come back pays twice"). And a FastPay or Qi Card payment
--          noted "ZainCash" sent the owner to the wrong statement (owner, 2026-12-13: fix the label).
-- SAFE:    A new index (nothing it could refuse), two new functions, a note's words: nothing saved changes. Without pg_cron,
--          pg_net or the Vault's 'payment_sweep_url' and 'payment_sweep_key' (the tests' database, a project not set up
--          yet), nothing is asked and nothing breaks. Cloud only: the table is cloud only.
-- MATCHES: sql/tables/customer_online_payment.sql; sql/rpc/finish_online_payment.sql; sql/rpc/list_waiting_online_payments.sql;
--          sql/rpc/wake_payment_sweep.sql; sql/RULES.md ONLINE PAYMENT GATEWAY RULE

CREATE INDEX customer_online_payment_waiting_idx ON public.customer_online_payment (created_at) WHERE status = 'pending';

-- rpc/finish_online_payment.sql
CREATE OR REPLACE FUNCTION public.finish_online_payment(p_id_business bigint, p_id bigint, p_paid boolean, p_reason text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE p record; v_mode text; v_take jsonb; v_tx bigint;
BEGIN
  IF p_paid IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'say whether the provider took the money', 'customer_online_payment', p_id);
  END IF;
  SELECT * INTO p FROM public.customer_online_payment WHERE id_business = p_id_business AND id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no such online payment', 'customer_online_payment', p_id);
  END IF;
  IF p.status <> 'pending' THEN
    RETURN pg_catalog.jsonb_build_object('status', p.status, 'id_reservation_transaction', p.id_reservation_transaction);
  END IF;
  IF NOT p_paid THEN
    UPDATE public.customer_online_payment SET status = 'failed', failure_reason = pg_catalog.left(COALESCE(p_reason, 'refused'), 500),
      updated_at = pg_catalog.now() WHERE id_business = p_id_business AND id = p_id;
    RETURN pg_catalog.jsonb_build_object('status', 'failed', 'id_reservation_transaction', NULL);
  END IF;
  IF p.provider_ref IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a paid try has the provider''s id', 'customer_online_payment', p_id);
  END IF;
  UPDATE public.customer_online_payment SET status = 'paid', paid_at = pg_catalog.now(), updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id = p_id;
  SELECT sync_type INTO v_mode FROM public.business WHERE id = p_id_business;
  IF v_mode = 'cloud' THEN
    BEGIN
      v_take := public.fn_take_payment(p_id_business, NULL, p.id_reservation, p.amount, p.id_currency, 'card', 0, NULL, 0, false,
        (SELECT CASE g.provider WHEN 'zaincash' THEN 'ZainCash' WHEN 'fastpay' THEN 'FastPay' WHEN 'qicard' THEN 'Qi Card' END
           FROM public.business_payment_gateway g WHERE g.id_business = p_id_business AND g.id = p.id_business_payment_gateway)
          || ' · online payment ' || p.id, NULL);
      v_tx := (v_take ->> 'payment')::bigint;
      UPDATE public.customer_online_payment SET id_reservation_transaction = v_tx WHERE id_business = p_id_business AND id = p_id;
    EXCEPTION WHEN OTHERS THEN
      v_tx := NULL;   -- the bill closed or was paid meanwhile: the payment stays paid, for staff to settle
    END;
  END IF;
  RETURN pg_catalog.jsonb_build_object('status', 'paid', 'id_reservation_transaction', v_tx);
END
$$;
ALTER FUNCTION public.finish_online_payment(bigint, bigint, boolean, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.finish_online_payment(bigint, bigint, boolean, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.finish_online_payment(bigint, bigint, boolean, text) TO fasolya_payments;

-- rpc/list_waiting_online_payments.sql
CREATE FUNCTION public.list_waiting_online_payments()
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_business', w.id_business, 'id', w.id,
           'provider', w.provider, 'provider_ref', w.provider_ref) ORDER BY w.created_at DESC), '[]'::jsonb)
    FROM (SELECT p.id_business, p.id, g.provider, p.provider_ref, p.created_at
            FROM public.customer_online_payment p
            JOIN public.business_payment_gateway g ON g.id_business = p.id_business AND g.id = p.id_business_payment_gateway
           WHERE p.status = 'pending' AND p.provider_ref IS NOT NULL
             AND p.created_at <= pg_catalog.now() - interval '1 minute' AND p.created_at > pg_catalog.now() - interval '60 minutes'
           ORDER BY p.created_at DESC
           LIMIT 100) w
$$;
ALTER FUNCTION public.list_waiting_online_payments() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_waiting_online_payments() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_waiting_online_payments() TO fasolya_payments;

-- rpc/wake_payment_sweep.sql
CREATE PROCEDURE public.wake_payment_sweep()
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v_url text; v_key text;
BEGIN
  IF public.list_waiting_online_payments() = '[]'::jsonb THEN RETURN; END IF;
  IF pg_catalog.to_regproc('net.http_post') IS NULL OR pg_catalog.to_regclass('vault.decrypted_secrets') IS NULL THEN RETURN; END IF;
  EXECUTE 'SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = $1' INTO v_url USING 'payment_sweep_url';
  EXECUTE 'SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = $1' INTO v_key USING 'payment_sweep_key';
  IF v_url IS NULL OR v_key IS NULL THEN RETURN; END IF;
  EXECUTE 'SELECT net.http_post(url := $1, body := $2, headers := $3)'
    USING v_url, '{}'::jsonb, pg_catalog.jsonb_build_object('Content-Type', 'application/json', 'x-sweep-key', v_key);
END
$$;
ALTER PROCEDURE public.wake_payment_sweep() OWNER TO CURRENT_USER;
REVOKE ALL ON PROCEDURE public.wake_payment_sweep() FROM PUBLIC;

-- every minute, where pg_cron is offered
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_catalog.pg_available_extensions WHERE name = 'pg_cron') THEN
    CREATE EXTENSION IF NOT EXISTS pg_cron;
    PERFORM cron.schedule('fasolya-wake-payment-sweep', '* * * * *', 'CALL public.wake_payment_sweep()');
  END IF;
END $$;
