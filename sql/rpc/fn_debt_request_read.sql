-- fn_debt_request_read(p_id_business bigint, p_id_reservation bigint, p_id_debt_request bigint) RETURNS jsonb
--
-- RUNS ON:   cloud only (the shop PC has its own function of the same name: rpc/fn_debt_request_read_local.sql)
-- PURPOSE:   DEBT CONFIRMED FIRST RULE (0235): one debt request of one bill, for close_bill and the debt guard
--            (trg_reservation_transaction_debt_join), which run on both servers and so never read the cloud-only table
--            themselves. Here it is read from debt_request.
-- INPUTS:    the business, the bill, the request
-- OUTPUT:    {"id", "status", "id_customer", "name", "phone", "amount"}, or NULL when the bill has no such request
-- TABLES:    debt_request, join_table (read)
-- LOCKS:     none: the caller holds the bill, and every staff writer of a request (ask, remove, close) takes the bill first;
--            the customer only moves a request on from 'pending', and account deletion only ends it. Why no row lock:
--            account deletion holds the customer's row and then a request, and closing a bill takes the customers' rows
--            when it ends their seats; locking the request here would take the two in the opposite order (a deadlock)
-- CHECKS:    none (the callers decide what each status means)
-- CALLED BY: rpc/close_bill.sql, triggers/fn_reservation_transaction_debt_join.sql
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    none

CREATE FUNCTION public.fn_debt_request_read(p_id_business bigint, p_id_reservation bigint, p_id_debt_request bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v jsonb;
BEGIN
  SELECT pg_catalog.jsonb_build_object('id', d.id, 'status', d.status, 'id_customer', j.id_customer, 'name', d.name,
           'phone', d.phone_number, 'amount', d.amount) INTO v
    FROM public.debt_request d JOIN public.join_table j ON j.id_business = d.id_business AND j.id = d.id_join_table
   WHERE d.id_business = p_id_business AND d.id = p_id_debt_request AND j.id_reservation = p_id_reservation;
  RETURN v;
END
$$;
ALTER FUNCTION public.fn_debt_request_read(bigint, bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_debt_request_read(bigint, bigint, bigint) FROM PUBLIC;
