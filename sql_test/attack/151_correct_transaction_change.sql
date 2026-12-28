-- sql_test/attack/151_correct_transaction_change.sql — 0447: correct_transaction p_change_amount & p_change_id_currency:
-- editing, adding, switching currency, or clearing cash change linked to a bill payment or debt payment in one atomic
-- correction, while keeping 11-arg legacy behavior, CORRECTION RATE RULE (0271), CHANGE CURRENCY RULE (0277, 0278)
-- and all security/validation guards intact.
-- Restaurant 901: base IQD 5000, USD 5001 (1 USD = 1,310 IQD); dish 5001 at 15,000; staff 5002 'nobody', 5003 'all'.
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
CREATE FUNCTION pg_temp.drawer(p_cur bigint) RETURNS numeric LANGUAGE sql AS
  $$ SELECT trim_scale(balance) FROM public.business_summary WHERE id_business = 901 AND id_currency = p_cur $$;
CREATE FUNCTION pg_temp.paid(p_bill bigint) RETURNS numeric LANGUAGE sql AS
  $$ SELECT trim_scale(paid) FROM public.reservation WHERE id_business = 901 AND id = p_bill $$;
CREATE FUNCTION pg_temp.live_change(p_pay bigint) RETURNS TABLE (cur bigint, amt numeric, base numeric, rate numeric, corr bigint) LANGUAGE sql AS
  $$ SELECT id_currency, trim_scale(amount), trim_scale(amount_in_base_currency), trim_scale(exchange_rate), id_corrected_transaction
       FROM public.reservation_transaction
      WHERE id_business = 901 AND id_payment_transaction = p_pay AND is_change AND id_reversed_transaction IS NULL $$;
CREATE FUNCTION pg_temp.empty_drawer(p_cur bigint) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v numeric;
BEGIN
  SELECT balance INTO v FROM public.business_summary WHERE id_business = 901 AND id_currency = p_cur;
  IF v > 0 THEN PERFORM atk.val(atk.owner(901), format('SELECT public.record_add_take_money(gen_random_uuid(), %s, %s)', -v, p_cur)); END IF;
END $$;

-- Seed cash drawers so change can be handed out in both IQD and USD
SELECT atk.allowed(atk.owner(901), 'SELECT public.record_add_take_money(gen_random_uuid(), 200000, 5000)', 'CT setup: 200,000 IQD float');
SELECT atk.allowed(atk.owner(901), 'SELECT public.record_add_take_money(gen_random_uuid(), 200, 5001)', 'CT setup: $200 USD float');

-- ── CT01: $50 USD + 50,500 IQD change on a 15,000 IQD closed bill → fixed to $20 USD + 11,200 IQD change ────────────
SELECT pg_temp.bill() AS b1 \gset
SELECT pg_temp.drawer(5000) AS iqd1, pg_temp.drawer(5001) AS usd1 \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 50, 5001, 'cash', 50500, 5000)$$, :b1),
  'CT01 setup: 15,000 IQD bill closed with $50 cash and 50,500 IQD change');
SELECT max(id) AS p1 FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :b1 AND type = 'payment' \gset
SELECT max(id) AS c1 FROM public.reservation_transaction WHERE id_business = 901 AND id_payment_transaction = :p1 AND is_change \gset

-- Without p_change_amount, lowering $50 → $20 still fails (50,500 >= 26,200)
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'cash', NULL, 5001, 20, NULL, 'was $20')$$, :p1),
  'INVALID_VALUE', 'CT01: omitting p_change_amount keeps old 50,500 IQD change which exceeds $20');

-- With p_change_amount = 11,200 IQD, the fix succeeds cleanly and stays idempotent on retry
SELECT gen_random_uuid() AS rk1 \gset
SELECT atk.val(atk.staff(901, 5003), format($$SELECT public.correct_transaction(%L, %s, 'cash', NULL, 5001, 20, NULL, 'gave $20 not $50', NULL, false, 5001, 11200, 5000)$$, :'rk1', :p1)) AS r1a \gset
SELECT atk.val(atk.staff(901, 5003), format($$SELECT public.correct_transaction(%L, %s, 'cash', NULL, 5001, 20, NULL, 'gave $20 not $50', NULL, false, 5001, 11200, 5000)$$, :'rk1', :p1)) AS r1b \gset
SELECT is(:'r1b'::jsonb, :'r1a'::jsonb, 'CT01: retry with same request key returns identical answer');
SELECT (:'r1a'::jsonb ->> 'corrected')::bigint AS p1_new \gset
SELECT is(pg_temp.paid(:b1), 15000::numeric, 'CT01: bill stays balanced at 15,000 IQD');
SELECT is(:'r1a'::jsonb -> 'settled', '{}'::jsonb, 'CT01: zero write-off and zero refund');
SELECT is((SELECT row(cur, amt, base, rate, corr)::text FROM pg_temp.live_change(:p1_new)),
  row(5000::bigint, -11200::numeric, -11200::numeric, 1::numeric, :c1::bigint)::text,
  'CT01: new change row is -11,200 IQD linked to new payment and old change row');
SELECT is(pg_temp.drawer(5001), (:usd1::numeric + 20), 'CT01: USD drawer holds +$20 (not +$50)');
SELECT is(pg_temp.drawer(5000), (:iqd1::numeric - 11200), 'CT01: IQD drawer lost 11,200 (not 50,500)');
SELECT is((SELECT details -> 'change' FROM public.log WHERE id_business = 901 AND table_name = 'reservation_transaction' AND record_id = :p1 ORDER BY id DESC LIMIT 1),
  '11200'::jsonb, 'CT01: log records the corrected change amount');

-- ── CT02: $20 + 11,200 IQD → $50 + 50,500 IQD (going UP), plus INSUFFICIENT_FUNDS when IQD drawer lacks cash ─────────
SELECT pg_temp.drawer(5000) AS iqd2 \gset
SELECT pg_temp.empty_drawer(5000);
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'cash', NULL, 5001, 50, NULL, 'was $50', NULL, false, 5001, 50500, 5000)$$, :p1_new),
  'INSUFFICIENT_FUNDS', 'CT02: raising change to 50,500 IQD is refused when IQD drawer has 0');
SELECT atk.allowed(atk.owner(901), format('SELECT public.record_add_take_money(gen_random_uuid(), %s, 5000)', :iqd2), 'CT02 setup: restore IQD drawer');
SELECT (atk.val(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'cash', NULL, 5001, 50, NULL, 'actually $50', NULL, false, 5001, 50500, 5000)$$, :p1_new))
  ->> 'corrected')::bigint AS p2_new \gset
SELECT is(pg_temp.paid(:b1), 15000::numeric, 'CT02: bill stays balanced at 15,000 IQD');
SELECT is(pg_temp.drawer(5001), (:usd1::numeric + 50), 'CT02: USD drawer holds +$50');
SELECT is(pg_temp.drawer(5000), (:iqd1::numeric - 50500), 'CT02: IQD drawer lost 50,500');

-- ── CT03: change-only edit (payment amount untouched) settles gap by refund or write-off ────────────────────────────
SELECT pg_temp.bill() AS b3 \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 20, 5001, 'cash', 11200, 5000)$$, :b3),
  'CT03 setup: $20 cash + 11,200 IQD change');
SELECT max(id) AS p3 FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :b3 AND type = 'payment' \gset
-- Lower change 11,200 → 10,000 (net +1,200 → refund 1,200 cash)
SELECT (atk.val(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, 'cash', 'only gave 10,000 back', NULL, false, 5000, 10000, 5000)$$, :p3))
  ->> 'corrected')::bigint AS p3b \gset
SELECT is(pg_temp.paid(:b3), 15000::numeric, 'CT03: lower change leaves bill balanced after 1,200 refund');
SELECT is((SELECT trim_scale(SUM(amount_in_base_currency)) FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :b3 AND type = 'refund' AND NOT is_change),
  -1200::numeric, 'CT03: 1,200 IQD refunded');
-- Raise change 10,000 → 11,000 (net -1,000 → write_off 1,000)
SELECT (atk.val(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, 'write_off', 'gave 11,000 back', NULL, false, 5000, 11000, 5000)$$, :p3b))
  ->> 'corrected')::bigint AS p3c \gset
SELECT is(pg_temp.paid(:b3), 15000::numeric, 'CT03: higher change leaves bill balanced after 1,000 write-off');
SELECT is((SELECT trim_scale(SUM(amount_in_base_currency)) FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :b3 AND type = 'write_off'),
  1000::numeric, 'CT03: 1,000 IQD written off');

-- ── CT04: clearing change (p_change_amount = 0) allows cash+change → card, and cash+change → base cash ──────────────
SELECT pg_temp.bill() AS b4 \gset
SELECT pg_temp.drawer(5000) AS iqd4, pg_temp.drawer(5001) AS usd4 \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 20, 5001, 'cash', 11200, 5000)$$, :b4),
  'CT04 setup: $20 cash + 11,200 IQD change');
SELECT max(id) AS p4 FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :b4 AND type = 'payment' \gset
-- Legacy 11-arg call to card still refused with CHANGE_NEEDS_CASH
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'card', NULL, NULL, 11.46, NULL, 'was card')$$, :p4),
  'CHANGE_NEEDS_CASH', 'CT04: legacy 11-arg switch to card without clearing change still refused');
-- Explicit p_change_amount = 0 clears change and switches to card
SELECT (atk.val(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'card', NULL, 5001, 11.46, NULL, 'was $11.46 card', NULL, false, 5001, 0, NULL)$$, :p4))
  ->> 'corrected')::bigint AS p4_card \gset
SELECT is((SELECT count(*)::int FROM pg_temp.live_change(:p4_card)), 0, 'CT04: no change row left on card payment');
SELECT is(pg_temp.paid(:b4), 15000::numeric, 'CT04: bill balanced at 15,000 ($11.46 capped at 1,310)');
SELECT is(pg_temp.drawer(5001), :usd4::numeric, 'CT04: USD cash drawer fully restored');
SELECT is(pg_temp.drawer(5000), :iqd4::numeric, 'CT04: IQD cash drawer fully restored');

-- ── CT05: adding foreign change, CHANGE CURRENCY RULE 1-cent snap, and CORRECTION RATE RULE on edited foreign change ──
SELECT pg_temp.bill() AS b5 \gset
SELECT pg_temp.drawer(5000) AS iqd5, pg_temp.drawer(5001) AS usd5 \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 15000, 5000, 'cash')$$, :b5),
  'CT05 setup: 15,000 IQD cash (no change)');
SELECT max(id) AS p5 FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :b5 AND type = 'payment' \gset
-- Correct 15,000 IQD → 20,000 IQD cash with $3.82 USD change (5,004.2 raw → snaps to -5,000)
SELECT atk.val(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'cash', NULL, 5000, 20000, NULL, 'gave 20,000 and $3.82 back', NULL, false, 5000, 3.82, 5001)$$, :p5)) AS r5a \gset
SELECT (:'r5a'::jsonb ->> 'corrected')::bigint AS p5b \gset
SELECT is(:'r5a'::jsonb -> 'settled', '{}'::jsonb, 'CT05: $3.82 snaps to 5,000 (zero write-off/refund)');
SELECT is((SELECT row(cur, amt, base, rate)::text FROM pg_temp.live_change(:p5b)),
  row(5001::bigint, -3.82::numeric, -5000::numeric, 1310::numeric)::text, 'CT05: new foreign change snapped to -5,000 at 1,310');
SELECT is(pg_temp.drawer(5000), (:iqd5::numeric + 20000), 'CT05: IQD drawer gained 20,000');
SELECT is(pg_temp.drawer(5001), (:usd5::numeric - 3.82), 'CT05: USD drawer lost $3.82');
SELECT is(current_setting('app.change_base', true), '', 'CT05: app.change_base cleared after correction');

-- Now USD rate jumps to 5,000 (so $3.81 at today's rate would be 19,050; $4.50 would exceed 20,000!)
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 5000, 'base_per_unit')$$, 'CT05 setup: USD rate rises to 5,000');
-- Editing the same-currency USD change $3.82 → $3.81 keeps the original change rate 1,310 (CORRECTION RATE RULE) and snaps to -5,000
SELECT atk.val(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'cash', NULL, 5000, 20000, NULL, 'actually $3.81', NULL, false, 5000, 3.81, 5001)$$, :p5b)) AS r5b \gset
SELECT (:'r5b'::jsonb ->> 'corrected')::bigint AS p5c \gset
SELECT is(:'r5b'::jsonb -> 'settled', '{}'::jsonb, 'CT05: $3.81 at original rate 1,310 still snaps to -5,000');
SELECT is((SELECT row(cur, amt, base, rate)::text FROM pg_temp.live_change(:p5c)),
  row(5001::bigint, -3.81::numeric, -5000::numeric, 1310::numeric)::text, 'CT05: edited same-currency change keeps original rate 1,310');
-- Editing to $4.50 (worth 5,895 at original rate 1,310 < 20,000, even though 4.50 * 5,000 = 22,500 > 20,000 at today's rate!)
-- verifies trg_reservation_transaction_change_cash agrees with fill_base on CORRECTION RATE RULE
SELECT (atk.val(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'cash', NULL, 5000, 20000, 'write_off', 'actually $4.50', NULL, false, 5000, 4.5, 5001)$$, :p5c))
  ->> 'corrected')::bigint AS p5d \gset
SELECT is((SELECT row(cur, amt, base, rate)::text FROM pg_temp.live_change(:p5d)),
  row(5001::bigint, -4.5::numeric, -5895::numeric, 1310::numeric)::text, 'CT05: $4.50 kept original rate 1,310 (not blocked by today''s 5,000 rate)');
SELECT is(pg_temp.paid(:b5), 15000::numeric, 'CT05: 895 IQD shortfall written off, bill balanced');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 1310, 'base_per_unit')$$, 'CT05 cleanup: USD rate back to 1,310');

-- ── CT06: debt_payment with cross-currency change edited, snapped, and cleared ───────────────────────────────────────
SELECT pg_temp.bill() AS b6 \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'debt', p_id_business_customer => 5000)$$, :b6),
  'CT06 setup: 15,000 IQD bill on Ahmed''s debt');
SELECT pg_temp.drawer(5000) AS iqd6, pg_temp.drawer(5001) AS usd6 \gset
SELECT (atk.val(atk.owner(901), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 50, 5001, 'cash', NULL, 50500, 5000)$$, :b6))
  ->> 'id')::bigint AS dp6 \gset
-- Fix $50 / 50,500 IQD → $20 / 11,200 IQD
SELECT (atk.val(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'cash', NULL, 5001, 20, NULL, 'was $20', NULL, false, NULL, 11200, 5000)$$, :dp6))
  ->> 'corrected')::bigint AS dp6b \gset
SELECT is(public.fn_bill_open_debt(901, :b6, 5000), 0::numeric, 'CT06: Ahmed owes 0 after fixing debt payment + change');
SELECT is(pg_temp.drawer(5001), (:usd6::numeric + 20), 'CT06: USD drawer +$20');
SELECT is(pg_temp.drawer(5000), (:iqd6::numeric - 11200), 'CT06: IQD drawer -11,200');
-- Clearing change while keeping $20 (26,200 > 15,000 owed) is refused with DEBT_OVERPAY
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'cash', NULL, 5001, 20, NULL, 'drop change', NULL, false, NULL, 0, NULL)$$, :dp6b),
  'DEBT_OVERPAY', 'CT06: dropping change on $20 debt payment overpays 15,000 debt');
-- Fix $20 / 11,200 IQD → 20,000 IQD cash + $3.82 USD change (snaps to -5,000, debt stays 0, zero drift)
SELECT (atk.val(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'cash', NULL, 5000, 20000, NULL, 'was 20,000 + $3.82', NULL, false, NULL, 3.82, 5001)$$, :dp6b))
  ->> 'corrected')::bigint AS dp6c \gset
SELECT is(public.fn_bill_open_debt(901, :b6, 5000), 0::numeric, 'CT06: Ahmed owes 0 with snapped $3.82 change');
SELECT is((SELECT base FROM pg_temp.live_change(:dp6c)), -5000::numeric, 'CT06: debt payment change snapped to -5,000');
-- Fix to 10,000 IQD card + p_change_amount = 0
SELECT (atk.val(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'card', NULL, 5000, 10000, NULL, 'was 10,000 card', NULL, false, NULL, 0, NULL)$$, :dp6c))
  ->> 'corrected')::bigint AS dp6d \gset
SELECT is(public.fn_bill_open_debt(901, :b6, 5000), 5000::numeric, 'CT06: Ahmed now owes 5,000');
SELECT is(pg_temp.drawer(5000), :iqd6::numeric, 'CT06: IQD cash drawer restored');
SELECT is(pg_temp.drawer(5001), :usd6::numeric, 'CT06: USD cash drawer restored');

-- ── CT07: attacks & refusals ─────────────────────────────────────────────────────────────────────────────────────────
SELECT (atk.val(atk.owner(901), $$SELECT public.add_currency('GBP', '£')$$) ->> 'id')::bigint AS gbp \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.set_exchange_rate(%s, 1500, 'base_per_unit')$$, :gbp), 'CT07 setup: GBP rate');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.update_currency(%s, 'GBP', '£', false)$$, :gbp), 'CT07 setup: GBP off');

SELECT pg_temp.bill() AS b7 \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 20, 5001, 'cash', 11200, 5000, 1000)$$, :b7),
  'CT07 setup: $20 + 11,200 IQD change + tip');
SELECT max(id) AS p7 FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :b7 AND type = 'payment' \gset
SELECT max(id) AS t7 FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :b7 AND type = 'tip' \gset

SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'cash', NULL, 5001, 20, NULL, 'neg', NULL, false, NULL, -1, 5000)$$, :p7),
  'NEGATIVE_VALUE', 'CT07: negative change amount refused');
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'cash', NULL, 5001, 20, NULL, 'dec', NULL, false, NULL, 10.1234, 5000)$$, :p7),
  'AMOUNT_DECIMALS', 'CT07: change with > 3 decimals refused');
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'cash', NULL, 5001, 20, NULL, 'nan', NULL, false, NULL, 'NaN'::numeric, 5000)$$, :p7),
  'NUMBER_TOO_BIG', 'CT07: change NaN refused');
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'cash', NULL, 5001, 20, NULL, 'big', NULL, false, NULL, 1e16, 5000)$$, :p7),
  'NUMBER_TOO_BIG', 'CT07: change > 10^15 refused');
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'cash', NULL, 5001, 20, NULL, 'cur only', NULL, false, NULL, NULL, 5000)$$, :p7),
  'INVALID_VALUE', 'CT07: change currency without change amount refused');
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'cash', NULL, 5001, 20, NULL, 'no cur', NULL, false, NULL, 1000, NULL)$$, :p7),
  'INVALID_VALUE', 'CT07: change > 0 without currency refused');
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'cash', NULL, 5001, 20, NULL, 'bad cur', NULL, false, NULL, 1000, 999999)$$, :p7),
  'NOT_FOUND', 'CT07: non-existent change currency refused');
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'cash', NULL, 5001, 20, NULL, 'off cur', NULL, false, NULL, 1, %s)$$, :p7, :gbp),
  'CURRENCY_INACTIVE', 'CT07: inactive change currency refused');
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'cash', NULL, 5001, 20, NULL, 'same cur', NULL, false, NULL, 5, 5001)$$, :p7),
  'INVALID_VALUE', 'CT07: same-currency change refused');
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'cash', NULL, 5001, 20, NULL, 'eq pay', NULL, false, NULL, 26200, 5000)$$, :p7),
  'INVALID_VALUE', 'CT07: change equal to payment refused');
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'cash', NULL, 5001, 20, NULL, 'over pay', NULL, false, NULL, 30000, 5000)$$, :p7),
  'INVALID_VALUE', 'CT07: change greater than payment refused');
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'card', NULL, 5001, 20, NULL, 'card chg', NULL, false, NULL, 1000, 5000)$$, :p7),
  'CHANGE_NEEDS_CASH', 'CT07: change > 0 on card refused');
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'cash', NULL, 5001, 1000, NULL, 'tip chg', NULL, false, NULL, 100, 5000)$$, :t7),
  'INVALID_VALUE', 'CT07: change on a tip row refused');
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'cash', NULL, 5001, 20, NULL, 'reval+chg', NULL, true, NULL, 100000, 5000)$$, :p7),
  'INVALID_VALUE', 'CT07: combining p_change_amount with p_revalue = true refused');
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'cash', NULL, 5001, 20, NULL, 'same', NULL, false, NULL, 11200, 5000)$$, :p7),
  'INVALID_VALUE', 'CT07: passing identical payment + identical change is nothing to correct');
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'card', NULL, 5001, 11.46, NULL, 'same 0', NULL, false, NULL, 0, NULL)$$, :p4_card),
  'INVALID_VALUE', 'CT07: passing p_change_amount = 0 when already no change and nothing else changed is refused');
SELECT atk.refused(atk.staff(901, 5002), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'cash', NULL, 5001, 20, NULL, 'no perm', NULL, false, NULL, 10000, 5000)$$, :p7),
  'NO_PERMISSION', 'CT07: staff without corrections refused');
SELECT atk.refused(atk.owner(902), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'cash', NULL, 5001, 20, NULL, 'other biz', NULL, false, NULL, 10000, 5000)$$, :p7),
  'NOT_FOUND', 'CT07: another business refused');

SELECT * FROM finish();
ROLLBACK;
