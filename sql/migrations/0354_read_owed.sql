-- 0354_read_owed
--
-- RUNS ON: both
-- WHAT:    read_owed answers the Dashboard's two money cards: what the business owes its suppliers and how much of it is late, and
--          what customers owe the business and on how many unpaid bills.
-- WHY:     owner, 2026-12-15: "let's show what is due for the suppliers, because we need to make payments and we forgot", "and how
--          much customers have to pay us for all the unpaid reservations".
-- SAFE:    a new function that only reads; nothing saved changes. An app on the version before never calls it.
-- MATCHES: sql/rpc/read_owed.sql
-- TESTS:   sql_test/attack/112_owed.sql

-- rpc/read_owed.sql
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
      'due', (SELECT COALESCE(pg_catalog.sum(b.total_due_base), 0) FROM public.business_supplier_summary b
                JOIN public.supplier s ON s.id_business = b.id_business AND s.id = b.id_supplier AND NOT s.is_deleted
               WHERE b.id_business = l.o_id_business),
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
