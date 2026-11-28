-- sql_test/attack/34_customer_photo.sql — category N28 (0148, CUSTOMER PHOTO RULE): the customer's picture. Every account
-- starts with Fasolya's illustration; only the customer changes theirs, only to a known choice, only to a file in their
-- own folder; the table refuses anything else written past the function; deleting the account erases it. (Uploading a
-- real file needs Supabase Storage: the 'own' case with a file is checked on the development project, run.sh dev.)
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

SELECT is((atk.val(atk.cust(atk.c(1)), 'SELECT public.get_my_profile()') ->> 'photo_choice'), 'default', 'N28 every account starts with the illustration');
SELECT atk.allowed(atk.cust(atk.c(1)), $$SELECT public.set_my_photo('none', NULL)$$, 'N28 allowed: none (initials)');
SELECT is((SELECT photo_choice FROM public.customer WHERE id = atk.c(1)), 'none', 'N28 saved');
SELECT is((SELECT photo_choice FROM public.customer WHERE id = atk.c(2)), 'default', 'N28 another customer''s picture is untouched');
SELECT atk.allowed(atk.cust(atk.c(1)), $$SELECT public.set_my_photo('default', NULL)$$, 'N28 allowed: back to the illustration');

SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.set_my_photo(%s)', a), 'INVALID_VALUE', 'N28 set_my_photo(' || a || ')')
  FROM unnest(ARRAY[$$'selfie', NULL$$, $$NULL, NULL$$, $$'own', NULL$$, $$'none', '00000000-0000-4000-8000-0000000000c1/x.webp'$$,
                    $$'own', '00000000-0000-4000-8000-0000000000c2/11111111-1111-4111-8111-111111111111.webp'$$,
                    $$'own', '00000000-0000-4000-8000-0000000000c1/11111111-1111-4111-8111-111111111111.png'$$,
                    $$'own', '../00000000-0000-4000-8000-0000000000c1/11111111-1111-4111-8111-111111111111.webp'$$]) a;
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.set_my_photo('none', NULL)$$, 'NO_PERMISSION', 'N28 a staff login');
SELECT atk.refused(atk.anon(), $$SELECT public.set_my_photo('none', NULL)$$, '42501', 'N28 not signed in');

-- DATABASE IS THE GATE: the table refuses a bad picture written straight in
SELECT throws_ok($$UPDATE public.customer SET photo_choice = 'selfie' WHERE id = '00000000-0000-4000-8000-0000000000c1'$$, '23514', NULL, 'N28 an unknown choice straight into the table');
SELECT throws_ok($$UPDATE public.customer SET photo_choice = 'own' WHERE id = '00000000-0000-4000-8000-0000000000c1'$$, '23514', NULL, 'N28 own without a file');
SELECT throws_ok($$UPDATE public.customer SET photo_choice = 'own', photo_path = '00000000-0000-4000-8000-0000000000c2/11111111-1111-4111-8111-111111111111.webp'
                   WHERE id = '00000000-0000-4000-8000-0000000000c1'$$, '23514', NULL, 'N28 a file in another customer''s folder');
SELECT throws_ok($$UPDATE public.customer SET photo_choice = NULL WHERE id = '00000000-0000-4000-8000-0000000000c1'$$, '23514', NULL, 'N28 no choice at all');
SELECT lives_ok($$UPDATE public.customer SET photo_choice = 'own', photo_path = '00000000-0000-4000-8000-0000000000c1/11111111-1111-4111-8111-111111111111.webp'
                  WHERE id = '00000000-0000-4000-8000-0000000000c1'$$, 'N28 a file in their own folder passes the table rule');

-- deleting the account erases the picture
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.set_my_photo('none', NULL)$$, 'N28 c5 chooses none');
SELECT atk.allowed(atk.cust(atk.c(5)), 'SELECT public.delete_customer_account()', 'N28 c5 deletes the account');
SELECT is((SELECT photo_path FROM public.customer WHERE id = atk.c(5)), NULL, 'N28 no photo kept on a deleted account');
SELECT throws_ok($$UPDATE public.customer SET photo_choice = 'own', photo_path = '00000000-0000-4000-8000-0000000000c5/11111111-1111-4111-8111-111111111111.webp'
                   WHERE id = '00000000-0000-4000-8000-0000000000c5'$$, '23514', NULL, 'N28 a deleted account cannot get a photo back');

SELECT * FROM finish();
ROLLBACK;
