-- sql_test/attack/119_admin_months.sql — an admin adds a month paid by hand, and takes back a month added by mistake
-- (SUBSCRIPTION RULE point 9, 0380). A month added starts where the paid time ends (or now, for an unpaid business, whose
-- cloud then takes new bills again), at the plan's price, once per request key; a reversal is only of a month an admin
-- added, only the latest, and moves the paid time back exactly. Categories C (who may), F (bad values), R (retry), S (state).
BEGIN;
\ir _setup.sql
SELECT FROM atk.admin_fresh();   -- the admin tables as a new database has them (_setup.sql)
SELECT * FROM no_plan();
CREATE FUNCTION pg_temp.adm(p_age interval DEFAULT '0') RETURNS jsonb LANGUAGE sql AS
  $$ SELECT jsonb_build_object('sub', 'aaaaaaaa-0000-4000-8000-000000000001', 'role', 'authenticated', 'email', 'support@fasolya.com',
       'amr', jsonb_build_array(jsonb_build_object('method', 'otp', 'timestamp', extract(epoch FROM now() - p_age)))) $$;
-- test-only time travel, as 23_subscription.sql: business b's months move into the past, so its paid time ended a minute ago
CREATE FUNCTION pg_temp.expire(p_b bigint) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_shift interval;
BEGIN
  SELECT max(expire_at) - now() + interval '1 minute' INTO v_shift FROM public.business_subscription WHERE id_business = p_b;
  ALTER TABLE public.business_subscription DISABLE TRIGGER trg_business_subscription_immutable;
  UPDATE public.business_subscription SET starts_at = starts_at - v_shift, expire_at = expire_at - v_shift WHERE id_business = p_b;
  ALTER TABLE public.business_subscription ENABLE TRIGGER trg_business_subscription_immutable;
  UPDATE public.business SET subscribed_until = (SELECT max(expire_at) FROM public.business_subscription
                                                  WHERE id_business = p_b AND reversed_at IS NULL) WHERE id = p_b;
END $$;
SELECT pg_temp.adm() AS sup, pg_temp.adm('20 minutes') AS sup_old, (SELECT id FROM public.subscription_plan WHERE is_default) AS plan,
       (SELECT subscribed_until FROM public.business WHERE id = 901) AS until_901 \gset
SELECT atk.allowed(:'sup', 'SELECT public.admin_sign_in()', 'setup: support@fasolya.com signs in');

-- S01 a month added to a business with paid time left starts where it ends; the plan's price; its admin_action row
SELECT atk.allowed(:'sup', format($$SELECT public.admin_add_month('11111111-0000-4000-8000-000000000001', 901, %s, 'cash, receipt 41')$$, :plan),
  'S01 support adds a month to 901, paid in cash');
SELECT is((SELECT subscribed_until FROM public.business WHERE id = 901), :'until_901'::timestamptz + interval '1 month',
  'S01 901''s paid time ends a month later than it did');
SELECT is((SELECT count(*) FROM public.business_subscription s JOIN public.subscription_plan p ON p.id = s.id_subscription_plan
            WHERE s.id_business = 901 AND s.payment_ref = 'admin:11111111-0000-4000-8000-000000000001'
              AND s.fee = p.fee AND s.currency_code = p.currency_code AND s.starts_at = :'until_901'::timestamptz)::int, 1,
  'S01 one paid month at the plan''s price, starting where the paid time ended');
SELECT is((SELECT count(*) FROM public.admin_action a JOIN public.admin_user u ON u.id = a.id_admin_user
            WHERE a.action = 'add_month' AND a.id_business = 901 AND a.reason = 'cash, receipt 41' AND u.email = 'support@fasolya.com'
              AND (a.details ->> 'id_business_subscription')::bigint = (SELECT id FROM public.business_subscription
                                                                         WHERE payment_ref = 'admin:11111111-0000-4000-8000-000000000001'))::int, 1,
  'S01 its admin_action row: who, which business, which month, why');

-- R01 the same tap again (a lost answer): the same month, nothing saved; the same key for another business is refused
SELECT atk.refused(:'sup', format($$SELECT public.admin_add_month('11111111-0000-4000-8000-000000000001', 901, %s, 'cash, receipt 41')$$, :plan),
  'ok', 'R01 Try again with the same key: answered, nothing saved');
SELECT atk.refused(:'sup', format($$SELECT public.admin_add_month('11111111-0000-4000-8000-000000000001', 902, %s, 'cash')$$, :plan),
  'INVALID_VALUE', 'R01 the same key for another business: refused');
-- S02 a second payment is a second tap with its own key: a second month, after the first
SELECT atk.allowed(:'sup', format($$SELECT public.admin_add_month('11111111-0000-4000-8000-000000000002', 901, %s, 'bank transfer 7781')$$, :plan),
  'S02 a second month for 901');
SELECT is((SELECT subscribed_until FROM public.business WHERE id = 901), :'until_901'::timestamptz + interval '1 month' + interval '1 month', 'S02 two months added');

-- F01 bad values: refused, nothing saved
SELECT atk.refused(:'sup', q, c, 'F01 ' || l) FROM (VALUES
  (format($$SELECT public.admin_add_month(NULL, 901, %s, 'cash')$$, :plan), 'INVALID_VALUE', 'no request key'),
  (format($$SELECT public.admin_add_month(gen_random_uuid(), 901, %s, 'x')$$, :plan), 'INVALID_VALUE', 'a reason of one letter'),
  (format($$SELECT public.admin_add_month(gen_random_uuid(), 901, %s, NULL)$$, :plan), 'INVALID_VALUE', 'no reason'),
  (format($$SELECT public.admin_add_month(gen_random_uuid(), 999999, %s, 'cash')$$, :plan), 'NOT_FOUND', 'a business that does not exist'),
  (format($$SELECT public.admin_add_month(gen_random_uuid(), NULL, %s, 'cash')$$, :plan), 'NOT_FOUND', 'no business'),
  ($$SELECT public.admin_add_month(gen_random_uuid(), 901, 999999, 'cash')$$, 'NOT_FOUND', 'a plan that does not exist'),
  ($$SELECT public.admin_add_month(gen_random_uuid(), 901, NULL, 'cash')$$, 'NOT_FOUND', 'no plan')) v(q, c, l);

-- C01 a change needs a fresh code; no business login is an admin, the business's own owner included (a free month for oneself)
SELECT atk.refused(:'sup_old', format($$SELECT public.admin_add_month(gen_random_uuid(), 901, %s, 'cash')$$, :plan), 'ADMIN_CODE_NEEDED',
  'C01 a code from 20 minutes ago: refused');
SELECT atk.refused(w, format($$SELECT public.admin_add_month(gen_random_uuid(), 901, %s, 'a free month')$$, :plan), 'NO_PERMISSION',
  'C01 refused for ' || coalesce(w ->> 'id_staff', w ->> 'login_kind', w ->> 'email', w ->> 'role'))
  FROM unnest(ARRAY[atk.owner_email(901), atk.owner(901), atk.staff(901, 5003), atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'),
                    atk.cust(atk.c(1))]) w;
SELECT atk.refused(atk.anon(), format($$SELECT public.admin_add_month(gen_random_uuid(), 901, %s, 'cash')$$, :plan), '42501', 'C01 not signed in');

-- S03 an unpaid business: refused a new bill; a month added starts now, and the new bill opens
SELECT pg_temp.expire(902);
SELECT atk.refused(atk.staff(902, 5001), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$, 'SUBSCRIPTION_EXPIRED', 'S03 902 is unpaid: no new bill');
SELECT atk.allowed(:'sup', format($$SELECT public.admin_add_month('11111111-0000-4000-8000-000000000003', 902, %s, 'cash at the office')$$, :plan),
  'S03 support adds a month to unpaid 902');
SELECT ok((SELECT starts_at FROM public.business_subscription WHERE payment_ref = 'admin:11111111-0000-4000-8000-000000000003') = now()
          AND (SELECT subscribed_until FROM public.business WHERE id = 902) = now() + interval '1 month', 'S03 the month starts now');
SELECT atk.allowed(atk.staff(902, 5001), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$, 'S03 902 opens a new bill again');

-- S04 reversing: not an earlier month; not the free month or a Stripe month; the latest one moves the paid time back by it
SELECT atk.refused(:'sup', format($$SELECT public.admin_reverse_month(%s, 'wrong business')$$,
         (SELECT id FROM public.business_subscription WHERE payment_ref = 'admin:11111111-0000-4000-8000-000000000001')),
  'ADMIN_NOT_LATEST_MONTH', 'S04 the first of two months: refused, the second comes after it');
SELECT atk.refused(:'sup', format($$SELECT public.admin_reverse_month(%s, 'not paid')$$,
         (SELECT id FROM public.business_subscription WHERE id_business = 903 AND payment_ref IS NULL)),
  'MONTH_PAID_ONLINE', 'S04 the free month: refused');
SELECT atk.refused(:'sup', $$SELECT public.admin_reverse_month(999999, 'no such')$$, 'NOT_FOUND', 'S04 a month that does not exist');
SELECT atk.refused(:'sup', format($$SELECT public.admin_reverse_month(%s, 'x')$$,
         (SELECT id FROM public.business_subscription WHERE payment_ref = 'admin:11111111-0000-4000-8000-000000000002')),
  'INVALID_VALUE', 'S04 a reason of one letter');
SELECT atk.refused(:'sup_old', format($$SELECT public.admin_reverse_month(%s, 'mistake')$$,
         (SELECT id FROM public.business_subscription WHERE payment_ref = 'admin:11111111-0000-4000-8000-000000000002')),
  'ADMIN_CODE_NEEDED', 'S04 an old code');
SELECT atk.refused(atk.owner_email(901), format($$SELECT public.admin_reverse_month(%s, 'mistake')$$,
         (SELECT id FROM public.business_subscription WHERE payment_ref = 'admin:11111111-0000-4000-8000-000000000002')),
  'NO_PERMISSION', 'S04 the business''s owner');
SELECT atk.allowed(:'sup', format($$SELECT public.admin_reverse_month(%s, 'the transfer never came')$$,
         (SELECT id FROM public.business_subscription WHERE payment_ref = 'admin:11111111-0000-4000-8000-000000000002')),
  'S04 support takes back 901''s second month');
SELECT is((SELECT subscribed_until FROM public.business WHERE id = 901), :'until_901'::timestamptz + interval '1 month',
  'S04 901''s paid time is back by exactly that month');
SELECT is((SELECT reversal_ref::text FROM public.business_subscription WHERE payment_ref = 'admin:11111111-0000-4000-8000-000000000002'),
  'admin:' || (SELECT id FROM public.business_subscription WHERE payment_ref = 'admin:11111111-0000-4000-8000-000000000002'), 'S04 marked reversed by an admin');
SELECT is((SELECT count(*) FROM public.admin_action WHERE action = 'reverse_month' AND id_business = 901 AND reason = 'the transfer never came')::int, 1,
  'S04 its admin_action row');
SELECT atk.refused(:'sup', format($$SELECT public.admin_reverse_month(%s, 'the transfer never came')$$,
         (SELECT id FROM public.business_subscription WHERE payment_ref = 'admin:11111111-0000-4000-8000-000000000002')),
  'ok', 'R02 reversing it again: answered, nothing saved');
-- S05 now the first month is the latest again, and may be taken back
SELECT atk.allowed(:'sup', format($$SELECT public.admin_reverse_month(%s, 'wrong business')$$,
         (SELECT id FROM public.business_subscription WHERE payment_ref = 'admin:11111111-0000-4000-8000-000000000001')),
  'S05 the first month, now the latest, is taken back');
SELECT is((SELECT subscribed_until FROM public.business WHERE id = 901), :'until_901'::timestamptz, 'S05 901''s paid time is what it was');

-- S06 a Stripe month is never taken back here
SELECT fee, currency_code AS cur FROM public.subscription_plan WHERE is_default \gset
SET LOCAL ROLE fasolya_billing;   -- the billing role reads no table: the price is read above, as 23_subscription.sql does
SELECT public.record_subscription_payment(904, :plan, 'pi_admin_test', :fee, :'cur') IS NOT NULL AS paid \gset
RESET ROLE;
SELECT atk.refused(:'sup', format($$SELECT public.admin_reverse_month(%s, 'refund')$$,
         (SELECT id FROM public.business_subscription WHERE payment_ref = 'pi_admin_test')), 'MONTH_PAID_ONLINE', 'S06 a Stripe month: refused');

-- S07 a closed business is given no month and has none taken back
UPDATE public.business SET closed_at = now() WHERE id = 903;
SELECT atk.refused(:'sup', format($$SELECT public.admin_add_month(gen_random_uuid(), 903, %s, 'cash')$$, :plan), 'BUSINESS_CLOSED', 'S07 a closed business');

SELECT is((SELECT string_agg(action, ',' ORDER BY id) FROM public.admin_action), 'add_month,add_month,add_month,reverse_month,reverse_month',
  'S08 every change has its one admin_action row');
-- R02 the key is looked up before anything is refused (0386, REQUEST KEY RULE): a month lands, its answer is lost, the
-- business is closed meanwhile; Try again answers that month instead of BUSINESS_CLOSED (before 0386 it was refused, and the
-- admin app's next tap, with a new key, added a second month). The same key with another reason is not this tap.
SELECT atk.allowed(:'sup', format($$SELECT public.admin_add_month('11111111-0000-4000-8000-000000000386', 902, %s, 'cash, receipt 386')$$, :plan),
  'R02 a month for 902');
UPDATE public.business SET closed_at = now() WHERE id = 902;   -- closed meanwhile (its own steps: 41_close_business.sql)
SELECT is(atk.val(:'sup', format($$SELECT public.admin_add_month('11111111-0000-4000-8000-000000000386', 902, %s, 'cash, receipt 386')$$, :plan)) ->> 'id',
          (SELECT id::text FROM public.business_subscription WHERE payment_ref = 'admin:11111111-0000-4000-8000-000000000386'),
          'R02 Try again after the business closed: the month the first try saved, not BUSINESS_CLOSED');
SELECT is((SELECT count(*)::int FROM public.business_subscription WHERE id_business = 902 AND payment_ref LIKE 'admin:%'), 2, 'R02 no month added: S03''s and this one');
SELECT atk.refused(:'sup', format($$SELECT public.admin_add_month('11111111-0000-4000-8000-000000000386', 902, %s, 'another reason')$$, :plan),
  'REQUEST_KEY_REUSED', 'R02 the same key with another reason: not this tap, nothing saved');
SELECT atk.refused(:'sup', format($$SELECT public.admin_add_month(gen_random_uuid(), 902, %s, 'cash')$$, :plan),
  'BUSINESS_CLOSED', 'R02 a new tap for the closed business: refused');

SELECT * FROM finish();
ROLLBACK;
