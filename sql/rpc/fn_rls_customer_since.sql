-- fn_rls_customer_since() RETURNS timestamptz
--
-- RUNS ON:   cloud only
-- PURPOSE:   For the customer read policies: when the login's current customer account started (customer.created_at). A
--            customer reads only their rows made since then, so an account opened again after "Delete my account" starts
--            empty and never shows the old account's orders, deliveries, table joins or debts (ONE LOGIN TWO APPS RULE
--            point 4, 0082). NULL when the login has no customer account, which shows nothing.
-- INPUTS:    none (the login)
-- OUTPUT:    the start time, or NULL
-- TABLES:    customer (read)
-- LOCKS:     none
-- CHECKS:    none (a read helper; the policy compares it)
-- CALLED BY: the read policies join_table_self_read, reservation_order_pending_self_read, debt_confirmation_self_read;
--            fn_rls_customer_order_current (deliveries); list_my_orders, list_my_debts, answer_debt
-- ACCESS:    granted to logins (authenticated), like the other RLS helpers: a policy runs it as the reader. SECURITY DEFINER,
--            SET search_path = ''; it reads only the caller's own row.
-- ERRORS:    none

CREATE FUNCTION public.fn_rls_customer_since()
RETURNS timestamptz
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT created_at FROM public.customer WHERE id = auth.uid() AND NOT is_deleted
$$;
ALTER FUNCTION public.fn_rls_customer_since() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_rls_customer_since() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_rls_customer_since() TO authenticated;
