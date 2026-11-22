-- 0038_finance_read_needs_permission
--
-- RUNS ON: both
-- WHAT:    The staff read policies of the money tables now need a money permission (FINANCE READ RULE): view_reports,
--          or the permission of the screen that works on that table. New fn_rls_staff_business_with(codes).
-- WHY:     Owner's decision, 2026-11-22: only staff with a finance permission see money. Before, every active staff
--          member read them. Example: Ali, a waiter with only take_orders, opened the drawer total, the expenses and
--          the supplier bills through the API. Found by sql_test/attack/09_privacy.sql (N05).
-- MATCHES: sql/rpc/fn_rls_staff_business_with.sql; sql/RULES.md FINANCE READ RULE

CREATE FUNCTION public.fn_rls_staff_business_with(p_codes text[])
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
     AND (s.is_admin OR EXISTS (SELECT 1 FROM public.access_permission ap JOIN public.access_list al ON al.id = ap.id_access_list
                                 WHERE ap.id_business = s.id_business AND ap.id_staff = s.id AND ap.is_active AND al.code = ANY (p_codes)))
$$;
ALTER FUNCTION public.fn_rls_staff_business_with(text[]) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_rls_staff_business_with(text[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_rls_staff_business_with(text[]) TO authenticated;

ALTER POLICY business_summary_staff_read ON public.business_summary
  USING (id_business = (SELECT public.fn_rls_staff_business_with(ARRAY['view_reports', 'cash_drawer', 'cancel_cash_drawer'])));
ALTER POLICY monthly_business_summary_snapshot_staff_read ON public.monthly_business_summary_snapshot
  USING (id_business = (SELECT public.fn_rls_staff_business_with(ARRAY['view_reports'])));
ALTER POLICY add_take_money_staff_read ON public.add_take_money
  USING (id_business = (SELECT public.fn_rls_staff_business_with(ARRAY['view_reports', 'cash_drawer', 'cancel_cash_drawer'])));
ALTER POLICY expenditure_staff_read ON public.expenditure
  USING (id_business = (SELECT public.fn_rls_staff_business_with(ARRAY['view_reports', 'expenses', 'cancel_expense'])));
ALTER POLICY invoice_staff_read ON public.invoice
  USING (id_business = (SELECT public.fn_rls_staff_business_with(ARRAY['view_reports', 'receive_stock', 'pay_suppliers', 'cancel_supplier_payment'])));
ALTER POLICY invoice_transaction_staff_read ON public.invoice_transaction
  USING (id_business = (SELECT public.fn_rls_staff_business_with(ARRAY['view_reports', 'pay_suppliers', 'cancel_supplier_payment'])));
ALTER POLICY invoice_discount_staff_read ON public.invoice_discount
  USING (id_business = (SELECT public.fn_rls_staff_business_with(ARRAY['view_reports', 'receive_stock', 'pay_suppliers', 'cancel_supplier_payment'])));
ALTER POLICY business_supplier_summary_staff_read ON public.business_supplier_summary
  USING (id_business = (SELECT public.fn_rls_staff_business_with(ARRAY['view_reports', 'receive_stock', 'pay_suppliers', 'cancel_supplier_payment'])));
