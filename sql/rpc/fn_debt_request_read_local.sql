-- fn_debt_request_read(p_id_business bigint, p_id_reservation bigint, p_id_debt_request bigint) RETURNS jsonb
--
-- RUNS ON:   local only (the cloud has its own function of the same name: rpc/fn_debt_request_read.sql)
-- PURPOSE:   DEBT CONFIRMED FIRST RULE, hybrid (0235): the shop PC's half of fn_debt_request_read. Debt requests live only
--            on the cloud, so the shop PC program asks it (read_bill_debts) and sets the answer in app.bill_debts for this
--            one transaction: {"id_reservation": 412, "requests": [{"id", "status", "id_customer", "name", "phone",
--            "amount"}, …]}. No answer for this bill, nothing is saved on a guess: DEBT_NEEDS_INTERNET names the bill, and
--            the program asks the cloud and runs the call once more. A tablet cannot set app.bill_debts: no function it
--            may call does.
-- INPUTS:    the business, the bill, the request
-- OUTPUT:    the request as the cloud answered it, or NULL when the bill has no such request
-- TABLES:    none (the setting only)
-- LOCKS:     none
-- CHECKS:    the cloud's answer is about this bill (DEBT_NEEDS_INTERNET otherwise)
-- CALLED BY: rpc/close_bill.sql, triggers/fn_reservation_transaction_debt_join_local.sql
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    DEBT_NEEDS_INTERNET (the bill in its id)

CREATE FUNCTION public.fn_debt_request_read(p_id_business bigint, p_id_reservation bigint, p_id_debt_request bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v jsonb := NULLIF(pg_catalog.current_setting('app.bill_debts', true), '')::jsonb;
BEGIN
  IF v IS NULL OR (v ->> 'id_reservation')::bigint IS DISTINCT FROM p_id_reservation THEN
    PERFORM public.fn_raise('DEBT_NEEDS_INTERNET', 'the debts the customers confirmed are known only on the cloud', 'reservation', p_id_reservation);
  END IF;
  RETURN (SELECT r FROM pg_catalog.jsonb_array_elements(COALESCE(v -> 'requests', '[]'::jsonb)) r
           WHERE (r ->> 'id')::bigint = p_id_debt_request LIMIT 1);
END
$$;
ALTER FUNCTION public.fn_debt_request_read(bigint, bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_debt_request_read(bigint, bigint, bigint) FROM PUBLIC;
