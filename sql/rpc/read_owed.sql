-- read_owed() RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   The Dashboard's two money cards (owner, 2026-12-15: "we need to make payments and we forgot"): what the business owes
--            its suppliers, how much of it is late and on how many invoices; and what customers owe the business, on how many
--            unpaid bills. Counted here, so the Dashboard never downloads invoices or debts to add them up.
-- INPUTS:    none
-- OUTPUT:    {"suppliers": {due, overdue_due, overdue} or null, "customers": {owed, customers, bills} or null}
--            due: the same total as under the Suppliers table: what is owed to each supplier, a supplier who owes the business
--            counting 0, never taken off what is owed to the others (0358; why: Fresh Farms owed 100,000 and Baghdad Drinks owing
--            back 30,000 showed 70,000 owed, less than the 100,000 overdue beside it); overdue: how many invoices are not paid with their due day before
--            the business's today, overdue_due: what they still owe; owed: the same total as the Customers table; customers: how
--            many owe; bills: how many closed bills a debt is still owed on. Money in the base currency. A part is null for a
--            login that may not see it, so the other still shows
-- TABLES:    supplier, business_supplier_summary, invoice, business_customer, reservation_transaction (read)
-- LOCKS:     none of its own (a read); fn_staff_login takes the business lock and the caller's staff row FOR SHARE
-- CHECKS:    a staff login; suppliers only for a supplier money permission (FINANCE READ RULE: the owner, view_reports, receive_stock,
--            pay_suppliers, cancel_supplier_payment), customers only for take_payment, manage_customers or corrections (DEBT
--            CUSTOMER READ RULE), as list_suppliers and list_customers
-- CALLED BY: staff app: Dashboard (shared/services/supabase/reports.ts, owed)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and staff from the
--            login, never from inputs (RPC ONLY RULE). Writes nothing, so it has no Log row (P10 reads-only list).
-- ERRORS:    NO_PERMISSION (not a staff login), STAFF_INACTIVE, LOGIN_AGAIN

CREATE FUNCTION public.read_owed()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_today date; v_suppliers jsonb; v_customers jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL);
  IF public.fn_has_permission(l.o_id_business, l.o_id_staff, 'view_reports')
     OR public.fn_has_permission(l.o_id_business, l.o_id_staff, 'receive_stock')
     OR public.fn_has_permission(l.o_id_business, l.o_id_staff, 'pay_suppliers')
     OR public.fn_has_permission(l.o_id_business, l.o_id_staff, 'cancel_supplier_payment') THEN
    v_today := public.fn_business_today(l.o_id_business);   -- the business's own day (TIME RULE)
    SELECT pg_catalog.jsonb_build_object(
      'due', (SELECT COALESCE(pg_catalog.sum(GREATEST(o.due, 0)), 0) FROM (   -- each supplier's own total, never below 0 (0358)
                SELECT pg_catalog.sum(b.total_due_base) AS due FROM public.business_supplier_summary b
                  JOIN public.supplier s ON s.id_business = b.id_business AND s.id = b.id_supplier AND NOT s.is_deleted
                 WHERE b.id_business = l.o_id_business GROUP BY b.id_supplier) o),
      'overdue_due', COALESCE(pg_catalog.sum(GREATEST(i.final_total_base - i.amount_paid_base, 0)), 0), 'overdue', pg_catalog.count(*))
      INTO v_suppliers
      FROM public.invoice i
      JOIN public.supplier s ON s.id_business = i.id_business AND s.id = i.id_supplier AND NOT s.is_deleted
     WHERE i.id_business = l.o_id_business AND NOT i.is_paid AND i.due_date < v_today;
  END IF;
  IF public.fn_has_permission(l.o_id_business, l.o_id_staff, 'take_payment')
     OR public.fn_has_permission(l.o_id_business, l.o_id_staff, 'manage_customers')
     OR public.fn_has_permission(l.o_id_business, l.o_id_staff, 'corrections') THEN
    WITH owing AS (
      SELECT c.id, c.debt FROM public.business_customer c
       WHERE c.id_business = l.o_id_business AND NOT c.is_deleted AND c.debt > 0
    ), bill AS (   -- only the bills of those who owe: each customer's part still owed on it (BILL DEBT RULE, as fn_bill_open_debt)
      SELECT t.id_reservation
        FROM owing o
        JOIN public.reservation_transaction t ON t.id_business = l.o_id_business AND t.id_business_customer = o.id
         AND t.type IN ('debt', 'debt_payment', 'debt_write_off')
       GROUP BY t.id_reservation, t.id_business_customer
      HAVING pg_catalog.sum(CASE WHEN t.type = 'debt' THEN t.amount_in_base_currency ELSE -t.amount_in_base_currency END) > 0
    )
    SELECT pg_catalog.jsonb_build_object('owed', (SELECT COALESCE(pg_catalog.sum(debt), 0) FROM owing),
             'customers', (SELECT pg_catalog.count(*) FROM owing), 'bills', (SELECT pg_catalog.count(DISTINCT id_reservation) FROM bill))
      INTO v_customers;
  END IF;
  RETURN pg_catalog.jsonb_build_object('suppliers', v_suppliers, 'customers', v_customers);
END
$$;
ALTER FUNCTION public.read_owed() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.read_owed() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.read_owed() TO authenticated;
