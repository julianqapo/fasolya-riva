-- sql_test/attack/133_correction_same_currency_change.sql — CHANGE GIVEN BACK RULE (0415): correcting a foreign cash
-- payment's currency to the currency of its change row cancels the old change row by reversal and never re-inserts a
-- same-currency change copy; trg_reservation_transaction_change_cash also refuses any direct same-currency change row.
-- Restaurant 901: base IQD 5000, USD 5001 (1 USD = 1,310 IQD); dish 5001 at 15,000; staff 5003 'all'.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE FUNCTION pg_temp.bill() RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v bigint;
BEGIN
  v := (atk.val(atk.staff(901, 5003), $q$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$q$) ->> 'id_reservation')::bigint;
  PERFORM atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', v));
  RETURN v;
END $$;

CREATE FUNCTION pg_temp.direct(p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_state text; v_detail text;
BEGIN
  BEGIN
    EXECUTE p_sql;
    SET CONSTRAINTS ALL IMMEDIATE;
    SET CONSTRAINTS ALL DEFERRED;
    RAISE EXCEPTION USING ERRCODE = 'P0999';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_detail = PG_EXCEPTION_DETAIL;
    RETURN CASE WHEN v_state = 'P0999' THEN 'saved' WHEN v_detail LIKE '{%code%' THEN v_detail::jsonb ->> 'code' ELSE v_state END;
  END;
END $f$;

-- seed IQD float so giving 11,200 IQD change never hits INSUFFICIENT_FUNDS
SELECT atk.val(atk.owner(901), $$SELECT public.record_add_take_money(gen_random_uuid(), 100000, 5000)$$);

-- ── SC01: $20 USD cash with 11,200 IQD change on a 15,000 IQD bill, corrected to 15,000 IQD cash ────────────────────
SELECT pg_temp.bill() AS b1 \gset
SELECT (SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000) AS iqd0 \gset
SELECT (SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5001) AS usd0 \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 20, 5001, 'cash', 11200, 5000)$$, :b1),
  'SC01 setup: 15,000 IQD bill closed with $20 USD cash and 11,200 IQD change');
SELECT max(id) AS p1 FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :b1 AND type = 'payment' \gset

SELECT (atk.val(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'cash', NULL, 5000, 15000, NULL, 'was IQD')$$, :p1))
  ->> 'corrected')::bigint AS p1_new \gset
SELECT is((SELECT count(*)::int FROM public.reservation_transaction
            WHERE id_business = 901 AND id_payment_transaction = :p1_new AND is_change), 0,
  'SC01: no same-currency IQD change row re-inserted on the new IQD payment');
SELECT is((SELECT count(*)::int FROM public.reservation_transaction
            WHERE id_business = 901 AND id_reservation = :b1 AND is_change AND id_reversed_transaction IS NOT NULL), 1,
  'SC01: old IQD change row was cancelled by reversal (append-only, nothing deleted)');
SELECT is((SELECT paid FROM public.reservation WHERE id_business = 901 AND id = :b1), 15000::numeric, 'SC01: bill stays balanced at 15,000');
SELECT is((SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000), (:iqd0::numeric + 15000),
  'SC01: IQD drawer gained exactly 15,000');
SELECT is((SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5001), :usd0::numeric,
  'SC01: USD drawer returned to its starting balance');

-- ── SC02: direct INSERT of a same-currency change row is refused by the table trigger ───────────────────────────────
SELECT is(pg_temp.direct(format($$INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type,
    payment_method, is_change, id_payment_transaction, amount, amount_in_base_currency, id_staff, note)
    VALUES (901, %s, 5000, 1, 'refund', 'cash', true, %s, -500, 0, 5003, 'same cur')$$, :b1, :p1_new)),
  'INVALID_VALUE', 'SC02: direct same-currency change row refused by trg_reservation_transaction_change_cash');

SELECT * FROM finish();
ROLLBACK;
