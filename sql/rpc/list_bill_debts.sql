-- list_bill_debts(p_id_reservation bigint) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   DEBT CONFIRMED FIRST RULE (0235): the Close bill window's guests and debt requests (fn_bill_debts): who sits
--            at this bill by nickname, and each request with the customer's name and phone only once confirmed. Read again
--            every few seconds while a request waits, so the window sees the answer.
-- INPUTS:    the bill
-- OUTPUT:    see fn_bill_debts
-- TABLES:    through fn_bill_debts (read)
-- LOCKS:     none (a read)
-- CHECKS:    permission 'take_payment'; the bill is this business's (NOT_FOUND)
-- CALLED BY: the staff app's Bill page (Close bill window), on the cloud; a hybrid shop PC answers its tablets through
--            list_bill_debts_server
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND

CREATE FUNCTION public.list_bill_debts(p_id_reservation bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_payment');
  RETURN public.fn_bill_debts(l.o_id_business, p_id_reservation);
END
$$;
ALTER FUNCTION public.list_bill_debts(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_bill_debts(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_bill_debts(bigint) TO authenticated;
