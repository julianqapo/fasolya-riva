-- sql_test/attack/124_admin_alerts.sql — the admin alert job (0385, ADMIN ALERT RULE): fn_admin_find_alerts writes one
-- alert per problem and moves it on while the problem lasts, never one per look; the sender's batch and its report
-- (admin_alert_batch, admin_alert_done) send each alert's email and push once, apart; nothing of it is granted to any login.
-- Set up by real steps where a function makes the state (errors by log_system_error, a backup by admin_record_backup, a PC
-- report, an alert address and a device by the admin's own functions); the clock is moved back by hand (time travel), as
-- in 23_subscription.sql. Categories C (who may), F (bad values), S (state), T (the table's own rule).
BEGIN;
\ir _setup.sql
SELECT FROM atk.admin_fresh();   -- the admin tables as a new database has them (_setup.sql)
SELECT * FROM no_plan();
SELECT jsonb_build_object('sub', 'aaaaaaaa-0000-4000-8000-000000000001', 'role', 'authenticated', 'email', 'support@fasolya.com',
       'amr', jsonb_build_array(jsonb_build_object('method', 'otp', 'timestamp', extract(epoch FROM now())))) AS sup,
       atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901') AS pc901 \gset
-- the development database's real alerts, backups and waiting notifications are put aside in this test's transaction
DELETE FROM public.admin_alert; DELETE FROM public.admin_backup_run;
UPDATE public.push_outbox SET sent_at = now(), claimed_at = now() WHERE sent_at IS NULL;
-- the alerts of one kind at one business (or none), newest first: "times@business" each
CREATE FUNCTION pg_temp.al(p_kind text) RETURNS text LANGUAGE sql AS
  $$ SELECT string_agg(times || '@' || coalesce(id_business::text, '-') || coalesce(':' || ref, ''), ',' ORDER BY id_business NULLS FIRST, ref, id DESC)
       FROM public.admin_alert WHERE kind = p_kind $$;
CREATE FUNCTION pg_temp.ago(p interval) RETURNS void LANGUAGE sql AS   -- every alert's times move back
  $$ UPDATE public.admin_alert SET first_at = first_at - p, last_at = last_at - p,
       email_sent_at = email_sent_at - p, push_sent_at = push_sent_at - p $$;
SELECT atk.allowed(:'sup', 'SELECT public.admin_sign_in()', 'setup: support signs in');

-- S01 no backup in 26 hours: one alert of no business; a second look only moves it on
SELECT is(public.fn_admin_find_alerts() >= 1, true, 'S01 the first look adds alerts');
SELECT is(pg_temp.al('backup_missing'), '1@-', 'S01 no backup: one alert, of no business');
SELECT is(public.fn_admin_find_alerts(), 0, 'S01 a second look adds nothing');
SELECT is(pg_temp.al('backup_missing'), '1@-', 'S01 still one alert');
SELECT public.admin_record_backup('fasolya-dev', 'fasolya-dev-2026-12-20T0459Z.dump.gpg', 52428800);
SELECT pg_temp.ago('2 hours');
SELECT is((SELECT last_at < now() - interval '1 hour' FROM public.admin_alert WHERE kind = 'backup_missing'), true, 'S01 a backup came: the alert is not moved on');
DELETE FROM public.admin_backup_run;   -- time travel: the copy is older than 26 hours
SELECT public.fn_admin_find_alerts();
SELECT is(pg_temp.al('backup_missing'), '1@-,1@-', 'S01 missing again after an hour of quiet: a new alert');

-- S02 critical errors: one alert per code at one business, counting up; warnings never alert
SELECT public.log_system_error(902, 'api', 'ATK_CRIT', 'one', '{}'::jsonb, 'critical') FROM generate_series(1, 3);
SELECT public.log_system_error(902, 'api', 'ATK_WARN', 'only a warning', '{}'::jsonb, 'warning');
SELECT public.log_system_error(0, 'api', 'ATK_CRIT', 'a customer''s own account', '{}'::jsonb, 'critical');
SELECT public.log_system_error(902, 'api', 'ATK BAD/CODE', 'odd code', '{}'::jsonb, 'critical');
UPDATE public.system_error_log SET created_at = created_at - interval '1 minute', received_at = received_at - interval '1 minute'
 WHERE error_code LIKE 'ATK%';   -- written a minute ago
SELECT public.fn_admin_find_alerts();
SELECT is((SELECT string_agg(x, ',' ORDER BY x) FROM (SELECT times || '@' || coalesce(id_business::text, '-') || ':' || ref AS x FROM public.admin_alert
            WHERE kind = 'critical_error' AND ref LIKE 'ATK%') s), '1@-:ATK_CRIT,1@902:ATK_BAD_CODE,3@902:ATK_CRIT',
          'S02 3 at 902 in one alert, the customer''s of no business, an odd code made safe; no warning');
SELECT public.fn_admin_find_alerts();
SELECT is((SELECT times FROM public.admin_alert WHERE kind = 'critical_error' AND id_business = 902 AND ref = 'ATK_CRIT'), 3, 'S02 a second look counts nothing twice');
SELECT public.log_system_error(902, 'api', 'ATK_CRIT', 'four', '{}'::jsonb, 'critical');
SELECT public.fn_admin_find_alerts();
SELECT is((SELECT count(*)::int || ':' || max(times) FROM public.admin_alert WHERE kind = 'critical_error' AND id_business = 902 AND ref = 'ATK_CRIT'), '1:4',
          'S02 a fourth within the hour: the same alert, 4 times');
-- quiet for 2 hours, then it fails again: a new alert, so it is emailed again
SELECT pg_temp.ago('2 hours');
UPDATE public.system_error_log SET created_at = created_at - interval '2 hours', received_at = received_at - interval '2 hours'
 WHERE error_code LIKE 'ATK%';
SELECT public.log_system_error(902, 'api', 'ATK_CRIT', 'again', '{}'::jsonb, 'critical');
SELECT public.fn_admin_find_alerts();
SELECT is((SELECT string_agg(times::text, ',' ORDER BY id DESC) FROM public.admin_alert WHERE kind = 'critical_error' AND id_business = 902 AND ref = 'ATK_CRIT'), '1,4',
          'S02 after 2 hours of quiet: a new alert of 1, the old one keeps its 4');
SELECT is((SELECT count(*)::int FROM public.admin_alert WHERE kind = 'critical_error' AND ref = 'ATK_BAD_CODE'), 1, 'S02 an old error is not alerted twice');

-- S03 a silent shop PC (901 hybrid, its PC never reported), then reporting: the alert stops moving on
UPDATE public.business SET sync_type = 'hybrid' WHERE id = 901;   -- as the switch to the shop PC ends (45_shop_pc_report.sql)
SELECT public.fn_admin_find_alerts();
SELECT is(pg_temp.al('shop_pc_silent'), '1@901', 'S03 901''s silent PC: one alert');
SELECT is((SELECT count(*)::int FROM public.admin_alert a CROSS JOIN LATERAL public.fn_shop_pc_health(a.id_business) h
            WHERE a.kind IN ('shop_pc_silent', 'sync_stuck') AND h.sync_problem IS NULL), 0, 'S03 only a PC the owner''s card also calls in trouble');
SELECT atk.allowed(:'pc901', 'SELECT public.report_local_server(NULL, NULL, 0)', 'S03 901''s PC reports');
SELECT pg_temp.ago('10 minutes');
SELECT public.fn_admin_find_alerts();
SELECT is((SELECT last_at < now() - interval '5 minutes' FROM public.admin_alert WHERE kind = 'shop_pc_silent' AND id_business = 901), true, 'S03 back in touch: not moved on');

-- S04 notifications waiting over 15 minutes in push_outbox (as fn_queue_paid_time_reminders writes them)
INSERT INTO public.push_outbox (id_business, event, ref, audience, created_at) VALUES (903, 'paid_time_ends', 'atk/3', 'owner', now() - interval '10 minutes');
SELECT public.fn_admin_find_alerts();
SELECT is(pg_temp.al('push_not_sent'), NULL, 'S04 waiting 10 minutes: no alert yet');
UPDATE public.push_outbox SET created_at = now() - interval '20 minutes' WHERE id_business = 903 AND ref = 'atk/3';
-- 0403: a device already has it and another must be tried later (push_later, 0402): the sender works, so no alert.
-- Fails on 0402: every admin was told "push not sent" while one phone's push service was busy
UPDATE public.push_outbox SET claimed_at = now(), sent_to = ARRAY['https://fcm.googleapis.com/fcm/send/has-it'] WHERE id_business = 903 AND ref = 'atk/3';
SELECT public.fn_admin_find_alerts();
SELECT is(pg_temp.al('push_not_sent'), NULL, 'S04 waiting 20 minutes, one device has it: no alert');
UPDATE public.push_outbox SET sent_to = '{}' WHERE id_business = 903 AND ref = 'atk/3';
SELECT public.fn_admin_find_alerts();
SELECT is(pg_temp.al('push_not_sent'), '1@903', 'S04 waiting 20 minutes: one alert for 903');

-- S05 a cloud business whose nightly check has not done yesterday by 03:00 its time (902 made 3 days ago; a time zone where it is noon now)
UPDATE public.business SET created_at = now() - interval '3 days',
       timezone = 'Etc/GMT' || to_char(extract(hour FROM now() AT TIME ZONE 'UTC')::int - 12, 'FMSG00') WHERE id = 902;
SELECT is((now() AT TIME ZONE (SELECT timezone FROM public.business WHERE id = 902))::time BETWEEN '11:00' AND '13:59', true, 'setup: it is about noon at 902');
INSERT INTO public.daily_job_run (id_business, last_day) VALUES (902, public.fn_business_today(902) - 1)
  ON CONFLICT (id_business) DO UPDATE SET last_day = EXCLUDED.last_day;   -- the job did yesterday
SELECT public.fn_admin_find_alerts();
SELECT is(pg_temp.al('nightly_job_missed'), NULL, 'S05 yesterday done: no alert');
UPDATE public.daily_job_run SET last_day = public.fn_business_today(902) - 3 WHERE id_business = 902;   -- the job stopped 2 nights ago
SELECT public.fn_admin_find_alerts();
SELECT is(pg_temp.al('nightly_job_missed'), '1@902', 'S05 two nights missed: one alert for 902');
SELECT is((SELECT count(*)::int FROM public.admin_alert a JOIN public.business b ON b.id = a.id_business
            WHERE a.kind = 'nightly_job_missed' AND (b.sync_type <> 'cloud' OR b.closed_at IS NOT NULL)), 0, 'S05 never a hybrid or closed business');

-- S06 the sender's batch: every waiting alert of the last day, with the addresses and the active admins' devices
SELECT atk.allowed(:'sup', $$SELECT public.admin_add_alert_email('dev@fasolya.com', 'the developer')$$, 'setup: an alert address');
SELECT atk.allowed(:'sup', $$SELECT public.admin_save_push_subscription('https://fcm.googleapis.com/fcm/send/atk124', 'p256', 'auth', 'ar')$$, 'setup: support''s phone');
SELECT is((SELECT count(*)::int FROM jsonb_array_elements(public.admin_alert_batch(50))),
          (SELECT count(*)::int FROM public.admin_alert WHERE first_at > now() - interval '1 day' AND (email_sent_at IS NULL OR push_sent_at IS NULL)),
          'S06 every waiting alert of the last day');
SELECT is((SELECT count(*)::int FROM jsonb_array_elements(public.admin_alert_batch(50)) e
            WHERE (e ->> 'first_at')::timestamptz < now() - interval '1 day'), 0, 'S06 never older than a day');
SELECT is((SELECT e - 'id' - 'first_at' FROM jsonb_array_elements(public.admin_alert_batch(50)) e WHERE e ->> 'kind' = 'push_not_sent'),
          jsonb_build_object('kind', 'push_not_sent', 'business', 'Attack 903', 'slug', (SELECT organization_slug FROM public.business WHERE id = 903),
            'ref', NULL, 'times', 1, 'email', true, 'push', true, 'emails', (SELECT jsonb_agg(email ORDER BY id) FROM public.admin_alert_email WHERE removed_at IS NULL),
            'devices', (SELECT jsonb_agg(jsonb_build_object('endpoint', endpoint, 'p256dh', p256dh, 'auth', auth_secret, 'language', language) ORDER BY id)
                          FROM public.admin_push_subscription)),
          'S06 one alert: its words, every address, every device');
SELECT is(jsonb_array_length(public.admin_alert_batch(1)), 1, 'S06 the batch size');
-- S07 the sender's report: email and push apart, once; a gone device is forgotten
SELECT is(public.admin_alert_done((SELECT id FROM public.admin_alert WHERE kind = 'push_not_sent'), false, true, ARRAY['https://fcm.googleapis.com/fcm/send/atk124']), true,
          'S07 the push went, the email failed, the device is gone');
SELECT is((SELECT (email_sent_at IS NULL) || ':' || (push_sent_at IS NOT NULL) FROM public.admin_alert WHERE kind = 'push_not_sent'), 'true:true', 'S07 the email waits, the push is done');
SELECT is((SELECT count(*)::int FROM public.admin_push_subscription WHERE endpoint = 'https://fcm.googleapis.com/fcm/send/atk124'), 0, 'S07 the gone device forgotten');
SELECT is((SELECT e ->> 'email' || ':' || (e ->> 'push') FROM jsonb_array_elements(public.admin_alert_batch(50)) e WHERE e ->> 'kind' = 'push_not_sent'), 'true:false',
          'S07 the next batch: only its email');
SELECT public.admin_alert_done((SELECT id FROM public.admin_alert WHERE kind = 'push_not_sent'), true, true, NULL);
SELECT is((SELECT count(*)::int FROM jsonb_array_elements(public.admin_alert_batch(50)) e WHERE e ->> 'kind' = 'push_not_sent'), 0, 'S07 both sent: no longer in the batch');
SELECT is(public.admin_alert_done(999999999, true, true, NULL), false, 'S07 an alert that is not there: false, nothing saved');
-- S08 the job itself runs on a database without pg_net or the Vault, sending nothing
CALL public.check_admin_alerts();
SELECT pass('S08 check_admin_alerts runs without pg_net');

-- S09 a shop PC's critical error that reaches the cloud a day late is still alerted (0387, 0388): found by received_at, the
-- cloud's moment of arrival, never by created_at, the PC's moment. Fails before 0388: it was older than the 24 hours read.
-- 901's PC (approved, reporting since S03) sends it as its log worker does; its numbers follow the ones already here
SELECT coalesce(max(id), 0) + 1 AS late_id, coalesce(max(counter), 0) + 1 AS late_counter
  FROM public.system_error_log WHERE origin = 'local' AND id_business = 901 \gset
CREATE FUNCTION pg_temp.late(p_id bigint, p_counter bigint, p_received_at timestamptz) RETURNS jsonb LANGUAGE sql AS $$   -- with a received_at of its own
  SELECT jsonb_build_array(jsonb_build_object('id', p_id, 'counter', p_counter, 'error_source', 'cron_job', 'error_code', 'ATK_LATE',
    'error_message', 'offline since the day before', 'severity', 'critical', 'created_at', now() - interval '30 hours', 'received_at', p_received_at)) $$;
SELECT is(atk.val(:'pc901', format('SELECT public.push_system_errors(%L)', pg_temp.late(:late_id, :late_counter, now() - interval '2 days'))),
          jsonb_build_object('accepted', jsonb_build_array(:late_id)), 'S09 901''s PC sends a critical error that happened 30 hours ago');
SELECT is((SELECT (created_at = now() - interval '30 hours') || ':' || (received_at = now()) FROM public.system_error_log
            WHERE origin = 'local' AND id_business = 901 AND id = :late_id), 'true:true',
          'S09 it keeps when it happened, and arrived now by the cloud''s clock: the received_at the PC sent changes nothing');
SELECT public.fn_admin_find_alerts();
SELECT is((SELECT count(*)::int || ':' || max(times) FROM public.admin_alert WHERE kind = 'critical_error' AND id_business = 901 AND ref = 'ATK_LATE'), '1:1',
          'S09 a day late, it is alerted: one alert, once');
-- its answer was lost and it is sent again 10 minutes later: the moment it first arrived stays, and nothing is counted twice
UPDATE public.system_error_log SET received_at = received_at - interval '10 minutes' WHERE origin = 'local' AND id_business = 901 AND id = :late_id;
SELECT pg_temp.ago('10 minutes');
SELECT is(atk.val(:'pc901', format('SELECT public.push_system_errors(%L)', pg_temp.late(:late_id, :late_counter, NULL))),
          jsonb_build_object('accepted', jsonb_build_array(:late_id)), 'S09 the same row sent again: confirmed');
SELECT is((SELECT received_at = now() - interval '10 minutes' FROM public.system_error_log WHERE origin = 'local' AND id_business = 901 AND id = :late_id), true,
          'S09 sent again: its first moment of arrival stays');
SELECT public.fn_admin_find_alerts();
SELECT is((SELECT count(*)::int || ':' || max(times) FROM public.admin_alert WHERE kind = 'critical_error' AND id_business = 901 AND ref = 'ATK_LATE'), '1:1',
          'S09 sent again: still one alert, once');
-- no login writes the moment of arrival itself
SELECT atk.refused(:'pc901', $$UPDATE public.system_error_log SET received_at = now() - interval '2 days' WHERE id_business = 901$$, '42501',
                   'S09 901''s PC cannot move received_at back');

-- F01 bad values: refused, nothing saved
SELECT throws_ok(q, '23514', NULL, 'F01 ' || l) FROM (VALUES
  ('SELECT public.admin_alert_batch(0)', 'an empty batch'), ('SELECT public.admin_alert_batch(51)', 'a batch too big'),
  ('SELECT public.admin_alert_batch(NULL)', 'no batch size'),
  ('SELECT public.admin_alert_done(NULL, true, true, NULL)', 'no alert'),
  ('SELECT public.admin_alert_done(1, NULL, true, NULL)', 'no email answer'),
  ('SELECT public.admin_alert_done(1, true, NULL, NULL)', 'no push answer'),
  ('SELECT public.admin_alert_done(1, true, true, array_fill(''x''::text, ARRAY[501]))', 'too many gone devices')) v(q, l);

-- T01 the table's own rule: every kind but backup_missing and critical_error is of a business; a critical error may be of none
SELECT throws_ok($$INSERT INTO public.admin_alert (kind, id_business) VALUES ('shop_pc_silent', NULL)$$, '23514', NULL, 'T01 a silent PC of no business: refused');
SELECT throws_ok($$INSERT INTO public.admin_alert (kind, id_business) VALUES ('backup_missing', 901)$$, '23514', NULL, 'T01 a backup of a business: refused');
SELECT lives_ok($$INSERT INTO public.admin_alert (kind, id_business, ref) VALUES ('critical_error', NULL, 'ATK_T01')$$, 'T01 a critical error of no business');
-- T02 an error row always has its moment of arrival (0387)
SELECT throws_ok($$INSERT INTO public.system_error_log (origin, id_business, error_source, error_code, error_message, severity, counter, received_at)
                   VALUES ('cloud', 901, 'api', 'ATK_T02', 'no arrival', 'info', 999999999, NULL)$$, '23502', NULL, 'T02 an error row without received_at: refused');

-- C01 nothing of the job or the sender is granted to any login
SELECT is(has_function_privilege(r, f, 'EXECUTE'), false, 'C01 ' || f || ' not for ' || r)
  FROM unnest(ARRAY['anon', 'authenticated', 'fasolya_local_server']) r,
       unnest(ARRAY['public.fn_admin_find_alerts()', 'public.check_admin_alerts()', 'public.admin_alert_batch(integer)',
                    'public.admin_alert_done(bigint,boolean,boolean,text[])']) f;
SELECT atk.refused(w, q, '42501', 'C02 ' || split_part(q, '(', 1) || ' refused for ' || coalesce(w ->> 'id_staff', w ->> 'email', w ->> 'role'))
  FROM unnest(ARRAY[:'sup'::jsonb, atk.owner(901), atk.cust(atk.c(1))]) w,
       unnest(ARRAY['SELECT public.fn_admin_find_alerts()', 'SELECT public.admin_alert_batch(1)', 'SELECT public.admin_alert_done(1, true, true, NULL)']) q;

SELECT * FROM finish();
ROLLBACK;
