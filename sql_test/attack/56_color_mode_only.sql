-- sql_test/attack/56_color_mode_only.sql — the look a person chose is saved in color_mode only (owner, 2026-12-01; 0196,
-- 0197): 'light', 'dark' or 'system' ("Automatic"). theme_id is gone from staff and customer; the functions still accept
-- p_theme_id from an app of the version before (CLAUDE.md, Going back) and save nothing from it.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- T01 GUARD: no table keeps a theme id beside color_mode (fails before 0196/0197)
SELECT is((SELECT COALESCE(string_agg(table_name, ', ' ORDER BY table_name), '') FROM information_schema.columns
            WHERE table_schema = 'public' AND column_name = 'theme_id'), '',
  'T01 GUARD no table has a theme_id column: color_mode is the one place the look is saved');

-- T02 staff: the owner chooses Dark; a theme id sent by an older app is accepted and saves nothing
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_my_theme(repeat('x', 500), 'dark')$$,
  'T02 allowed: Dark, with an older app''s theme id (refused for being long before 0196, now not read)');
SELECT is((SELECT color_mode::text FROM public.staff WHERE id_business = 901 AND is_admin), 'dark', 'T02 color_mode is dark');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_my_theme(NULL, 'system')$$, 'T02 allowed: back to Automatic');
SELECT is((SELECT color_mode::text FROM public.staff WHERE id_business = 901 AND is_admin), 'system', 'T02 color_mode is system');
SELECT atk.refused(atk.owner(901), $$SELECT public.set_my_theme(NULL, NULL)$$, 'INVALID_VALUE', 'T02 no mode: refused, nothing saved');
SELECT atk.refused(atk.owner(902), $$SELECT public.set_my_theme(NULL, 'blue')$$, '22P02', 'T02 a mode that is not light, dark or system: refused by the type');

-- T03 a new staff member starts on Automatic, whatever theme id an older app sends
SELECT atk.allowed(atk.owner(901), $$SELECT public.add_staff('t03.cook', 'Strong-Pass-2026!', 'dark')$$, 'T03 allowed: add a member with an older app''s theme id');
SELECT is((SELECT color_mode::text FROM public.staff WHERE id_business = 901 AND username = 't03.cook'), 'system', 'T03 the new member starts on Automatic');

-- T04 customer: the mode is saved, the theme id is not read, and the profile no longer answers one
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.update_my_profile('Sara', 'Sara', repeat('x', 500), 'light')$$,
  'T04 allowed: Light, with an older app''s theme id');
SELECT is((SELECT color_mode::text FROM public.customer WHERE id = atk.c(5)), 'light', 'T04 color_mode is light');
SELECT atk.refused(atk.cust(atk.c(5)), $$SELECT public.update_my_profile('Sara', 'Sara', NULL, NULL)$$, 'INVALID_VALUE', 'T04 no mode: refused, nothing saved');
SELECT is((SELECT (NOT (p ? 'theme_id'))::text || ' ' || (p ->> 'color_mode')
             FROM (SELECT atk.val(atk.cust(atk.c(5)), 'SELECT public.get_my_profile()') AS p) x), 'true light',
  'T04 the profile answers color_mode and no theme_id');

SELECT * FROM finish();
ROLLBACK;
