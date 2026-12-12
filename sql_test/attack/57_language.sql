-- sql_test/attack/57_language.sql — the app language a person chose is saved on their own row (owner, 2026-12-01; 0198,
-- 0199): staff.language through set_my_language, customer.language through set_my_customer_language. Only 'en', 'ar',
-- 'syr' and 'ku' are saved, by the function and by the table itself (DATABASE IS THE GATE RULE); NULL = never chosen.
-- Each fails before 0198/0199, when neither the columns nor the functions existed.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE FUNCTION pg_temp.direct(p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_state text;
BEGIN
  BEGIN
    EXECUTE p_sql;
    RAISE EXCEPTION USING ERRCODE = 'P0999';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE;
    RETURN CASE v_state WHEN 'P0999' THEN 'saved' ELSE v_state END;
  END;
END $f$;

-- G01 staff: a new row has none chosen; the owner picks Kurdish, then English; a retry saves the same once more
-- everyone else's row before: the development project has staff who chose a language (Riva Test's owner chose English)
SELECT md5(coalesce(string_agg(id_business || '.' || id || ':' || coalesce(language::text, ''), ',' ORDER BY id_business, id), '')) AS staff_others
  FROM public.staff WHERE NOT (id_business = 901 AND is_admin) \gset
SELECT is((SELECT language FROM public.staff WHERE id_business = 901 AND is_admin), NULL, 'G01 none chosen yet: the device keeps its own');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_my_language('ku')$$, 'G01 allowed: Kurdish');
SELECT is((SELECT language FROM public.staff WHERE id_business = 901 AND is_admin)::text, 'ku', 'G01 saved on their own row');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_my_language('en')$$, 'G01 allowed: English');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_my_language('en')$$, 'G01 allowed: the same again ("Try again")');
SELECT is((SELECT language FROM public.staff WHERE id_business = 901 AND is_admin)::text, 'en', 'G01 English saved');
SELECT is((SELECT md5(coalesce(string_agg(id_business || '.' || id || ':' || coalesce(language::text, ''), ',' ORDER BY id_business, id), ''))
  FROM public.staff WHERE NOT (id_business = 901 AND is_admin)), :'staff_others', 'G01 nobody else''s row changed, in this business or another');
SELECT is((SELECT count(*) FROM public.log WHERE id_business = 901 AND table_name = 'staff' AND details ->> 'language' = 'en'), 2::bigint,
  'G01 each change leaves a Log row');

-- G02 staff: only the four languages; nothing else is saved
SELECT atk.refused(atk.owner(901), format('SELECT public.set_my_language(%L)', x.l), 'INVALID_VALUE', 'G02 refused: ' || x.why)
  FROM (VALUES (NULL, 'none'), ('fr', 'a language the app does not have'), ('EN', 'capitals'), ('', 'empty'),
               ('english', 'a name in place of the code')) x(l, why);

-- G03 the table itself refuses any other value, written past the function
SELECT is(pg_temp.direct($$UPDATE public.staff SET language = 'fr' WHERE id_business = 901 AND is_admin$$), '23514',
  'G03 the staff table refuses a language the app does not have');
SELECT is(pg_temp.direct($$UPDATE public.customer SET language = 'fr' WHERE id = atk.c(5)$$), '23514',
  'G03 the customer table refuses one too');

-- G04 customer: Sara picks Kurdish; her profile answers it; only the four languages
SELECT is((atk.val(atk.cust(atk.c(5)), 'SELECT public.get_my_profile()') ->> 'language'), NULL, 'G04 none chosen yet');
-- everyone else's row before: the development project has customers who chose a language
SELECT md5(coalesce(string_agg(id || ':' || coalesce(language, ''), ',' ORDER BY id), '')) AS others FROM public.customer WHERE id <> atk.c(5) \gset
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.set_my_customer_language('ku')$$, 'G04 allowed: Kurdish');
SELECT is((atk.val(atk.cust(atk.c(5)), 'SELECT public.get_my_profile()') ->> 'language'), 'ku', 'G04 her profile answers Kurdish');
SELECT is((SELECT md5(coalesce(string_agg(id || ':' || coalesce(language, ''), ',' ORDER BY id), '')) FROM public.customer WHERE id <> atk.c(5)), :'others', 'G04 nobody else''s row changed');
SELECT atk.refused(atk.cust(atk.c(5)), format('SELECT public.set_my_customer_language(%L)', x.l), 'INVALID_VALUE', 'G04 refused: ' || x.why)
  FROM (VALUES (NULL, 'none'), ('fr', 'a language the app does not have'), ('KU', 'capitals')) x(l, why);

-- G05 each login saves only its own: a customer cannot use the staff one, staff cannot use the customer one
SELECT atk.refused(atk.cust(atk.c(5)), $$SELECT public.set_my_language('ar')$$, 'NO_PERMISSION', 'G05 a customer calling the staff one: refused');
SELECT atk.refused(atk.owner(901), $$SELECT public.set_my_customer_language('ar')$$, 'NO_PERMISSION', 'G05 staff calling the customer one: refused');

-- G06 a deleted account opened again starts with no language chosen, like a new one
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.delete_customer_account()$$, 'G06 setup: Sara deletes her account');
SELECT atk.refused(atk.cust(atk.c(5)), $$SELECT public.set_my_customer_language('ar')$$, 'CUSTOMER_INACTIVE', 'G06 a deleted account saves nothing');
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.register_customer('Sara', 'sara')$$, 'G06 setup: she opens a new account');
SELECT is((SELECT language FROM public.customer WHERE id = atk.c(5)), NULL, 'G06 the new account has no language chosen');

-- G07 GUARD: logins read every staff column but password_hash (PASSWORD HASH RULE), so a column added later cannot be
-- forgotten in the grant. Fails before 0200, when the staff app could not read language back at sign-in.
SELECT is((SELECT COALESCE(string_agg(a.attname, ', ' ORDER BY a.attname), '') FROM pg_attribute a
            WHERE a.attrelid = 'public.staff'::regclass AND a.attnum > 0 AND NOT a.attisdropped AND a.attname <> 'password_hash'
              AND NOT has_column_privilege('authenticated', 'public.staff', a.attname, 'SELECT')), '',
  'G07 GUARD every staff column but password_hash is readable by logins');
SELECT ok(NOT has_column_privilege('authenticated', 'public.staff', 'password_hash', 'SELECT'), 'G07 password_hash stays unreadable');
SELECT is(atk.val(atk.owner(901), $$SELECT to_jsonb(s.language) FROM public.staff s WHERE s.is_admin$$) #>> '{}', 'en',
  'G07 the owner reads their own language back');

SELECT * FROM finish();
ROLLBACK;
