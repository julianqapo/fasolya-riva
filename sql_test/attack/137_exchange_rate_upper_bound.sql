-- sql_test/attack/137_exchange_rate_upper_bound.sql — set_exchange_rate (0419): refuses rates above 10^12 cleanly with
-- NUMBER_TOO_BIG instead of overflowing NUMERIC(30,15) with a raw 22003 error.
-- Restaurant 901: base IQD 5000, USD 5001.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

SELECT atk.refused(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 1000000000000000, 'base_per_unit')$$,
  'NUMBER_TOO_BIG', 'ER01: 10^15 base_per_unit refused cleanly with NUMBER_TOO_BIG (fails before 0419: raw 22003)');
SELECT atk.refused(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 1000000000001, 'units_per_base')$$,
  'NUMBER_TOO_BIG', 'ER01: above 10^12 units_per_base refused with NUMBER_TOO_BIG');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 1000000000, 'units_per_base')$$,
  'ER01: 10^9 still allowed');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 1310, 'base_per_unit')$$,
  'ER01: normal rate restored');

SELECT * FROM finish();
ROLLBACK;
