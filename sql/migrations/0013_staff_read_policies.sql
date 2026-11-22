-- 0013_staff_read_policies
--
-- RUNS ON: both
-- WHAT:    The read policies (RLS) for staff and owner logins: every synced table and the business row
--          are readable only for the login's own business, and only while the login is an active
--          staff member (fn_rls_staff_business). The two fixed lists are readable by every login.
--          There are no INSERT, UPDATE or DELETE policies anywhere: logins write only through
--          functions (RPC ONLY RULE).
-- WHY:     BUSINESS ISOLATION RULE and STAFF STILL ACTIVE RULE for reads: a waiter of Adam's café must
--          never read Riva's bills, and a removed waiter must read nothing from the next request on.
--          Customer and server policies come in their own migrations.
-- MATCHES: sql/rpc/fn_rls_staff_business.sql; the RLS lines of every sql/tables/ file.

-- rpc/fn_rls_staff_business.sql
CREATE FUNCTION public.fn_rls_staff_business()
RETURNS bigint
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT s.id_business FROM public.staff s
   WHERE s.id_business = NULLIF(auth.jwt() ->> 'id_business', '')::bigint
     AND s.id = NULLIF(auth.jwt() ->> 'id_staff', '')::bigint
     AND s.is_active AND NOT s.is_deleted
$$;
ALTER FUNCTION public.fn_rls_staff_business() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_rls_staff_business() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_rls_staff_business() TO authenticated;

CREATE POLICY business_type_read ON public.business_type FOR SELECT TO authenticated USING (true);
CREATE POLICY access_list_read ON public.access_list FOR SELECT TO authenticated USING (true);
CREATE POLICY business_staff_read ON public.business FOR SELECT TO authenticated
  USING (id = (SELECT public.fn_rls_staff_business()));

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['currency', 'staff', 'access_permission', 'exchange_rate', 'exchange_rate_history', 'business_summary', 'monthly_business_summary_snapshot', 'business_invoice_counter', 'place', 'booking', 'menu', 'menu_printer', 'product', 'product_price', 'product_price_history', 'product_img', 'product_prep', 'supplier', 'business_supplier_summary', 'expenditure_type', 'shortcut_order', 'invoice', 'invoice_discount', 'invoice_transaction', 'product_finish', 'reservation', 'reservation_discount', 'business_customer', 'reservation_order', 'product_finish_movement', 'reservation_transaction', 'expenditure', 'add_take_money', 'customer_order_tracking', 'order_status', 'log'] LOOP
    EXECUTE pg_catalog.format('CREATE POLICY %1$s_staff_read ON public.%1$I FOR SELECT TO authenticated
      USING (id_business = (SELECT public.fn_rls_staff_business()))', t);
  END LOOP;
END $$;
