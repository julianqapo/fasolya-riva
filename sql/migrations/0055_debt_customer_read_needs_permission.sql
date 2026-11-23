-- 0055_debt_customer_read_needs_permission
--
-- RUNS ON: both
-- WHAT:    The staff read policy of business_customer (the business's own customer list: names, phones, debts) needs
--          take_payment, manage_customers or corrections, or the owner (DEBT CUSTOMER READ RULE).
-- WHY:     Owner's decision, 2026-11-22. Before, every active staff member read the whole list. Example: a stock helper with
--          a login only for deliveries read "Ahmed Karim, 0770 987 6543, owes 350,000". Found by the attack plan, round 2 (G5).
-- MATCHES: sql/tables/business_customer.sql; sql/RULES.md DEBT CUSTOMER READ RULE

ALTER POLICY business_customer_staff_read ON public.business_customer
  USING (id_business = (SELECT public.fn_rls_staff_business_with(ARRAY['take_payment', 'manage_customers', 'corrections'])));
