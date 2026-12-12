-- 0287_ask_debt_refuses_inactive_customer
--
-- RUNS ON: cloud
-- WHAT:    fn_ask_debt (behind ask_debt and ask_debt_server) refuses with CUSTOMER_INACTIVE when the guest is an inactive
--          customer of this business (business_customer.is_active = false, linked by id_customer), before the question is
--          sent to their phone. It locks that customer row after the bill (bill → business_customer).
-- WHY:     An inactive customer takes no new debt, and close_bill refused it only at Close, after the guest had already
--          said yes on their phone. Example: the owner turned Omar's Active off; Omar sat at table 5 with the app, the
--          waiter asked 30,000, Omar confirmed and shared his phone, and Close said "This customer was removed".
-- SAFE:    Same inputs and output; one more refusal. No table changes; no row is touched by the migration itself.
-- MATCHES: sql/rpc/fn_ask_debt.sql; sql/RULES.md DEBT CONFIRMED FIRST RULE
-- TESTS:   sql_test/attack/63_debt_requests.sql (N36: an inactive guest is refused and nothing is saved; Active on again,
--          the question goes)

-- rpc/fn_ask_debt.sql
CREATE OR REPLACE FUNCTION public.fn_ask_debt(p_id_business bigint, p_id_staff bigint, p_id_join_table bigint, p_amount numeric)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE j public.join_table%ROWTYPE; v_closed boolean; v_active boolean; v_id bigint;
BEGIN
  IF p_amount IS NULL OR p_amount = 0 THEN PERFORM public.fn_raise('INVALID_VALUE', 'how much is the debt', 'join_table', p_id_join_table); END IF;
  IF p_amount < 0 THEN PERFORM public.fn_raise('NEGATIVE_VALUE', 'a debt is more than 0', 'join_table', p_id_join_table); END IF;
  PERFORM public.fn_check_amount(p_amount, 'join_table', p_id_join_table);
  SELECT * INTO j FROM public.join_table WHERE id_business = p_id_business AND id = p_id_join_table;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no such guest at this business', 'join_table', p_id_join_table); END IF;
  SELECT is_discharged INTO v_closed FROM public.reservation WHERE id_business = p_id_business AND id = j.id_reservation FOR UPDATE;
  IF v_closed THEN PERFORM public.fn_raise('BILL_CLOSED', 'the bill is closed', 'reservation', j.id_reservation); END IF;
  SELECT * INTO j FROM public.join_table WHERE id_business = p_id_business AND id = p_id_join_table;   -- read again under the bill
  IF j.is_discharged THEN PERFORM public.fn_raise('CUSTOMER_LEFT', 'this guest left the table', 'join_table', p_id_join_table); END IF;
  IF EXISTS (SELECT 1 FROM public.debt_request WHERE id_business = p_id_business AND id_join_table = p_id_join_table
               AND status IN ('pending', 'confirmed')) THEN
    PERFORM public.fn_raise('DEBT_ALREADY_ASKED', 'this guest already has a debt asked: remove it to ask another amount', 'join_table', p_id_join_table);
  END IF;
  -- an inactive customer takes no new debt (close_bill refuses it): said now, before their phone asks them (0287)
  SELECT is_active INTO v_active FROM public.business_customer
   WHERE id_business = p_id_business AND id_customer = j.id_customer AND NOT is_deleted FOR UPDATE;
  IF v_active = false THEN
    PERFORM public.fn_raise('CUSTOMER_INACTIVE', 'this customer is inactive: turn Active on in Customers to allow a new debt', 'join_table', p_id_join_table);
  END IF;
  INSERT INTO public.debt_request (id_business, id_join_table, id_staff, amount)
  VALUES (p_id_business, p_id_join_table, p_id_staff, p_amount) RETURNING id INTO v_id;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.fn_ask_debt(bigint, bigint, bigint, numeric) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_ask_debt(bigint, bigint, bigint, numeric) FROM PUBLIC;
