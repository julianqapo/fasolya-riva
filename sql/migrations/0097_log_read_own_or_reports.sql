-- 0097_log_read_own_or_reports
--
-- RUNS ON: both
-- WHAT:    LOG READ RULE. The staff read policy of log (the change history): the owner and staff with view_reports read
--          every row of their business; any other active staff member reads only the rows of their own actions
--          (log.id_staff = the login's id_staff). System rows (id_staff NULL) and other people's rows are hidden from them.
-- WHY:     Owner's decision, 2026-11-24. Every active staff member read the whole history, and its rows hold the very facts
--          the FINANCE READ RULE and the DEBT CUSTOMER READ RULE hide. Example: a dishwasher with no permission read
--          "drawer: 500,000 put in", "expense: 300,000", "supplier paid 5,000" and "Ahmed Karim, debt, note: owes for the
--          wedding" in the history, while the drawer, expenses and customer list showed them nothing.
-- MATCHES: sql/tables/log.sql; sql/RULES.md LOG READ RULE, FINANCE READ RULE

ALTER POLICY log_staff_read ON public.log
  USING (id_business = (SELECT public.fn_rls_staff_business_with(ARRAY['view_reports']))
         OR (id_business = (SELECT public.fn_rls_staff_business())
             AND id_staff = NULLIF((SELECT auth.jwt()) ->> 'id_staff', '')::bigint));
