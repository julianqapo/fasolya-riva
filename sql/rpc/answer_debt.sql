-- answer_debt(p_id_business bigint, p_id_debt_confirmation bigint, p_confirm boolean) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   DEBT CONFIRMATION RULE: the customer confirms or denies a debt a business put on their app account. The
--            answer is final. It changes nothing in the business's books: a denial marks the debt disputed for the owner.
--            Only the current customer account's debts: an account opened again after deletion starts empty (0082).
-- INPUTS:    the business; the question (debt_confirmation row); true = confirm, false = deny (choice)
-- OUTPUT:    {"id", "status"}
-- TABLES:    debt_confirmation (update), reservation_transaction (read)
-- LOCKS:     the question's row FOR UPDATE
-- CHECKS:    a customer login (NO_PERMISSION, CUSTOMER_INACTIVE); an answer (INVALID_VALUE); the customer's own question
--            at that business whose debt row was not reversed/moved (NOT_FOUND: another customer's or a cancelled debt looks
--            the same as a missing one, 0432); still pending
--            (DEBT_ALREADY_ANSWERED). The same answer again returns the first result (a "Try again"). Allowed also for a
--            closed business, so a customer can always deny a debt.
-- CALLED BY: the customer app, "My debts"
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the customer is auth.uid().
-- ERRORS:    NO_PERMISSION, CUSTOMER_INACTIVE, INVALID_VALUE, NOT_FOUND, DEBT_ALREADY_ANSWERED

CREATE FUNCTION public.answer_debt(p_id_business bigint, p_id_debt_confirmation bigint, p_confirm boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_status text; v_tx bigint; v_new text;
BEGIN
  v_me := public.fn_customer_login();
  IF p_confirm IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'confirm or deny', 'debt_confirmation', p_id_debt_confirmation); END IF;
  SELECT status, id_reservation_transaction INTO v_status, v_tx FROM public.debt_confirmation
   WHERE id_business = p_id_business AND id = p_id_debt_confirmation AND id_customer = v_me
     AND created_at >= public.fn_rls_customer_since() FOR UPDATE;   -- an old account's debt is not this account's (0082)
  IF NOT FOUND OR EXISTS (SELECT 1 FROM public.reservation_transaction x
                           WHERE x.id_business = p_id_business AND x.id_reversed_transaction = v_tx) THEN
    PERFORM public.fn_raise('NOT_FOUND', 'debt not found', 'debt_confirmation', p_id_debt_confirmation);
  END IF;
  v_new := CASE WHEN p_confirm THEN 'confirmed' ELSE 'denied' END;
  IF v_status = 'pending' THEN
    UPDATE public.debt_confirmation SET status = v_new, answered_at = pg_catalog.now()
     WHERE id_business = p_id_business AND id = p_id_debt_confirmation;
  ELSIF v_status <> v_new THEN
    PERFORM public.fn_raise('DEBT_ALREADY_ANSWERED', 'you already answered this debt', 'debt_confirmation', p_id_debt_confirmation);
  END IF;
  RETURN pg_catalog.jsonb_build_object('id', p_id_debt_confirmation, 'status', v_new);
END
$$;
ALTER FUNCTION public.answer_debt(bigint, bigint, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.answer_debt(bigint, bigint, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.answer_debt(bigint, bigint, boolean) TO authenticated;
