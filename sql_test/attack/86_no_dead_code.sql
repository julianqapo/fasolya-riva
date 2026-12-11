-- sql_test/attack/86_no_dead_code.sql — NO DEAD CODE (0283): no function of the database holds a block that can never run
-- ("IF false", "ELSIF false", "WHEN false THEN"), because such a block reads as a rule that is not there.
-- Fails before 0283: fn_reconcile_fix (the nightly recount) held six "IF false" copies of the closed bill's
-- CLOSED_BILL_UNBALANCED alarm, in its batch, product, invoice, supplier total, business total and customer parts, so a reader
-- believed a wrong product_finish.item_left waits for a person when it is always corrected. Its behaviour test:
-- sql_test/60_nightly_jobs.sql. Restaurant 901: staff 5003 'all'.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- DC01 catalog guard: every function of the database, today's and every future one
SELECT is((SELECT string_agg(p.proname, ', ' ORDER BY p.proname) FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
            AND p.prosrc ~* '\m(IF|ELSIF|WHEN)\s+false\M'),
  NULL, 'DC01 no function holds a block that can never run (fails before 0283: fn_reconcile_fix)');

-- DC02 the nightly recount is the system's own: no login calls it, not even the owner, so nobody can correct a total by hand
-- or set off its alarm (only the job runner, run_daily_jobs, and the shop PC's own role may)
SELECT atk.refused(atk.owner(901), 'SELECT public.fn_reconcile_fix(901, ''batch'', 1)', '42501', 'DC02 the owner cannot run the recount fix');
SELECT atk.refused(atk.staff(901, 5003), 'SELECT public.fn_reconcile_fix(901, ''bill'', 5000)', '42501', 'DC02 staff cannot run the recount fix');
SELECT atk.refused(atk.cust(atk.c(1)), 'SELECT public.fn_reconcile_fix(901, ''customer'', 1)', '42501', 'DC02 a customer cannot run the recount fix');
SELECT atk.refused(atk.anon(), 'SELECT public.fn_reconcile_fix(901, ''summary'', 5000)', '42501', 'DC02 nobody signed out can run it');
SELECT ok(NOT has_function_privilege('authenticated', 'public.fn_reconcile_fix(bigint, text, bigint)', 'EXECUTE')
      AND NOT has_function_privilege('anon', 'public.fn_reconcile_fix(bigint, text, bigint)', 'EXECUTE'),
  'DC02 no login role holds EXECUTE on fn_reconcile_fix');

SELECT * FROM finish();
ROLLBACK;
