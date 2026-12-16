-- 0361_payment_page_under_bill_lock
--
-- RUNS ON: cloud
-- WHAT:    ONLINE PAYMENT GATEWAY RULE point 7: a try gets the provider's page only under its bill's lock. set_online_payment_ref
--          locks the try, then its bill (the order finish_online_payment keeps); trg_online_payment_ref_in_time locks the bill
--          too and, for a try that pays a bill, refuses the page (PAYMENT_TRY_FAILED) once the bill's money no longer covers it:
--          final_total less what it shows paid less every try on its way (fn_bill_online_amounts' pending, this one included)
--          below 0. A debt's try is checked as before.
-- WHY:     the save checked "the try still holds the bill" without the bill's lock that start_online_payment holds while it
--          counts the tries on their way, and with the time its own transaction began. Example: Sara's Pay full of 48,000
--          (customer_online_payment.amount) is saved with Qi Card's id (provider_ref) at 59.9 seconds while Ali's Pay full starts
--          at 60.1; Ali's start no longer counts Sara's try, Sara's save still thinks it holds: both get a page, both pay
--          48,000, and the cashier gives 48,000 back. Now one waits for the other, and Sara's page is refused.
-- SAFE:    one replaced function with the same inputs and output, one replaced trigger function; no row changes.
--          Cloud only: the table is cloud only.
-- MATCHES: sql/rpc/set_online_payment_ref.sql; sql/triggers/fn_online_payment_ref_in_time.sql;
--          sql/tables/customer_online_payment.sql; sql/RULES.md ONLINE PAYMENT GATEWAY RULE point 7
-- TESTS:   sql_test/attack/115_payment_page_under_bill_lock.sql

-- rpc/set_online_payment_ref.sql
CREATE OR REPLACE FUNCTION public.set_online_payment_ref(p_id_business bigint, p_id bigint, p_ref text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE p record;
BEGIN
  IF p_ref IS NULL OR pg_catalog.char_length(p_ref) NOT BETWEEN 1 AND 100 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'ZainCash''s id is 1 to 100 characters', 'customer_online_payment', p_id);
  END IF;
  SELECT status, provider_ref, created_at, id_reservation INTO p FROM public.customer_online_payment WHERE id_business = p_id_business AND id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no such online payment', 'customer_online_payment', p_id);
  END IF;
  IF p.status <> 'pending' OR p.provider_ref IS NOT NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'this try already has ZainCash''s id or is finished', 'customer_online_payment', p_id);
  END IF;
  -- the bill, after the try (0361): the table's guard counts its money under this lock
  PERFORM 1 FROM public.reservation WHERE id_business = p_id_business AND id = p.id_reservation FOR UPDATE;
  IF NOT public.fn_online_payment_holds(NULL, p.created_at) THEN
    PERFORM public.fn_raise('PAYMENT_TRY_FAILED', 'this try no longer holds the bill: no page for it, tap again', 'customer_online_payment', p_id);
  END IF;
  UPDATE public.customer_online_payment SET provider_ref = p_ref, updated_at = pg_catalog.now() WHERE id_business = p_id_business AND id = p_id;
END
$$;
ALTER FUNCTION public.set_online_payment_ref(bigint, bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_online_payment_ref(bigint, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_online_payment_ref(bigint, bigint, text) TO fasolya_payments;

-- triggers/fn_online_payment_ref_in_time.sql
CREATE OR REPLACE FUNCTION public.fn_online_payment_ref_in_time()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE r record; v_pending numeric;
BEGIN
  IF NEW.provider_ref IS NOT NULL AND (TG_OP = 'INSERT' OR OLD.provider_ref IS NULL) THEN
    IF NOT public.fn_online_payment_holds(NULL, CASE WHEN TG_OP = 'INSERT' THEN NEW.created_at ELSE OLD.created_at END) THEN
      PERFORM public.fn_raise('PAYMENT_TRY_FAILED', 'this try no longer holds the bill: no page for it, tap again', 'customer_online_payment', NEW.id);
    END IF;
    IF NEW.status = 'pending' AND NEW.id_business_customer IS NULL THEN
      SELECT final_total, paid INTO r FROM public.reservation WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
      -- an update: the row as it was holds the bill, so it is counted already; an insert is not in the table yet
      v_pending := (public.fn_bill_online_amounts(NEW.id_business, NEW.id_reservation, NEW.id_customer) ->> 'pending')::numeric
                   + CASE WHEN TG_OP = 'INSERT' THEN NEW.amount ELSE 0 END;
      IF r.final_total - r.paid - v_pending < 0 THEN
        PERFORM public.fn_raise('PAYMENT_TRY_FAILED', 'the bill''s money is paid or being paid by someone else: no page for this try, tap again',
          'customer_online_payment', NEW.id);
      END IF;
    END IF;
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_online_payment_ref_in_time() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_online_payment_ref_in_time() FROM PUBLIC;

