-- 0157_server_reads_customer_nickname
--
-- RUNS ON: cloud
-- WHAT:    The business's active local server (device token, login_kind 'server' or 'sync') may read the customers who
--          joined a table or placed an app order at its business: the same rows staff read (customer_staff_read), and
--          only the columns every login may read (id, nickname, …; never name or email: CUSTOMER NAME READ RULE, 0054).
-- WHY:     In hybrid the Online orders page asks the shop PC, and the shop PC reads the waiting orders from the cloud
--          with its own login (APPROVAL ORDER step 0). The orders came through, but the nickname of who sent each one
--          did not: the server login could read no customer row, so every order said "App customer".
--          Example: Lana orders two grills for pickup; the waiter sees "App customer" and calls out the wrong name.
-- MATCHES: sql/tables/customer.sql (RLS); sql/RULES.md CUSTOMER NAME READ RULE
CREATE POLICY customer_server_read ON public.customer FOR SELECT TO authenticated
  USING (NOT is_deleted AND (
    EXISTS (SELECT 1 FROM public.join_table j WHERE j.id_business = (SELECT public.fn_rls_server_business()) AND j.id_customer = customer.id)
    OR EXISTS (SELECT 1 FROM public.reservation_order_pending p WHERE p.id_business = (SELECT public.fn_rls_server_business()) AND p.id_customer = customer.id)));
