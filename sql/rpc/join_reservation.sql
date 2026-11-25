-- join_reservation(p_id_business bigint, p_id_reservation bigint, p_join_token uuid) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   A customer joins a bill by scanning its QR code (HOW A CUSTOMER JOINS A BILL). Scanning twice is harmless; joining
--            a new bill first ends the customer's other open joins anywhere (LEAVING RULE). A closed bill or a wrong code
--            is never found.
-- INPUTS:    the business, the bill and its random join code, all from the QR
-- OUTPUT:    {"id_join_table": the join, "id_reservation": the bill}
-- TABLES:    reservation (lock), join_table (read, insert, update)
-- LOCKS:     the business lock; the customer's own row FOR UPDATE, so two scans by one account at the same moment run one
--            after the other and the second ends the first's join (ONE PLACE RULE, 0105); the bill FOR UPDATE; the
--            one-open-join UNIQUE rules
-- CHECKS:    a customer login with an account (NOT_FOUND); an open business (BUSINESS_CLOSED); the bill open with this code (NOT_FOUND)
-- CALLED BY: the customer app (QR scan)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the customer is auth.uid().
-- ERRORS:    NO_PERMISSION, NOT_FOUND, BUSINESS_CLOSED

CREATE FUNCTION public.join_reservation(p_id_business bigint, p_id_reservation bigint, p_join_token uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb; v_j record;
BEGIN
  v_me := public.fn_customer_login();

  PERFORM public.fn_block_on_lockdown(p_id_business);
  -- ONE PLACE RULE (0105): the account's own row first, so a second scan at another business waits and then sees this join
  PERFORM 1 FROM public.customer WHERE id = v_me AND NOT is_deleted FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no account', 'customer', NULL); END IF;
  PERFORM 1 FROM public.reservation WHERE id_business = p_id_business AND id = p_id_reservation AND join_token = p_join_token
     AND NOT is_discharged FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', 'This table is not open yet, or the code is wrong. Ask the waiter, or try again in a moment.', 'reservation', NULL);
  END IF;
  SELECT id INTO v_id FROM public.join_table WHERE id_business = p_id_business AND id_reservation = p_id_reservation
     AND id_customer = v_me AND NOT is_discharged;
  IF v_id IS NOT NULL THEN RETURN pg_catalog.jsonb_build_object('id_join_table', v_id, 'id_reservation', p_id_reservation); END IF;
  FOR v_j IN SELECT id_business, id FROM public.join_table WHERE id_customer = v_me AND NOT is_discharged ORDER BY id_business, id LOOP
    PERFORM public.fn_discharge_join_row(v_j.id_business, v_j.id);
  END LOOP;
  INSERT INTO public.join_table (id_business, id_customer, id_reservation) VALUES (p_id_business, v_me, p_id_reservation) RETURNING id INTO v_id;
  RETURN pg_catalog.jsonb_build_object('id_join_table', v_id, 'id_reservation', p_id_reservation);
END
$$;
ALTER FUNCTION public.join_reservation(bigint, bigint, uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.join_reservation(bigint, bigint, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.join_reservation(bigint, bigint, uuid) TO authenticated;
