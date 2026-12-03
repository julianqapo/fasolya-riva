-- sql_test/attack/60_printers.sql — PRINTER RULE (0208): a printer is named once, known by the number it keeps from the
-- factory, with its own paper. Attacks: no permission, another business's printer, a bad number, name or paper, a name
-- already used, an address in the number's place, a "Try again", and the bad rows written straight into the tables.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();
SELECT (atk.val(atk.owner(901), $$SELECT public.set_printer('net:00:11:62:aa:bb:01', '  Kitchen ', 80)$$) ->> 'id')::bigint AS kitchen \gset
SELECT (atk.val(atk.owner(901), $$SELECT public.set_printer('usb:04b8:0202:X5ZK001', 'Cashier', 58)$$) ->> 'id')::bigint AS cashier \gset
SELECT (atk.val(atk.owner(902), $$SELECT public.set_printer('net:00:11:62:aa:bb:01', 'Kitchen', 58)$$) ->> 'id')::bigint AS other \gset
SELECT is((SELECT name || ' ' || paper_mm FROM public.printer WHERE id_business = 901 AND id = :kitchen), 'Kitchen 80', 'R01 saved, the name without the spaces around it');
SELECT is((SELECT count(*) FROM public.printer WHERE id_business IN (901, 902) AND hardware_id = 'net:00:11:62:aa:bb:01'), 2::bigint,
  'R01 two businesses may hold the same number and name: each its own row');

-- R02 the same printer again: one row, changed; a "Try again" changes and logs nothing
SELECT is((atk.val(atk.owner(901), $$SELECT public.set_printer('net:00:11:62:aa:bb:01', 'Grill', 58)$$) ->> 'id')::bigint, :kitchen::bigint, 'R02 a new name and paper: the same printer');
SELECT is((SELECT details FROM public.log WHERE id_business = 901 AND table_name = 'printer' AND record_id = :kitchen ORDER BY id DESC LIMIT 1),
  '{"name":{"old_value":"Kitchen","new_value":"Grill"},"paper_mm":{"old_value":80,"new_value":58}}'::jsonb, 'R02 the change history says what changed');
SELECT count(*) AS logs FROM public.log WHERE id_business = 901 \gset
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_printer('net:00:11:62:aa:bb:01', 'Grill', 58)$$, 'R02 a "Try again" is allowed');
SELECT is((SELECT count(*) FROM public.log WHERE id_business = 901), :logs::bigint, 'R02 and leaves no second Log row');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_printer('net:00:11:62:aa:bb:01', 'GRILL', 58)$$, 'R02 its own name in capitals is not "taken"');

-- R03 refused, nothing saved
SELECT atk.refused(atk.owner(901), format('SELECT public.set_printer(%L, %L, %L::integer)', hw, name, mm), 'INVALID_VALUE', 'R03 ' || why)
  FROM (VALUES ('', 'Bar', '80', 'no number'), (NULL, 'Bar', '80', 'no number at all'), ('192.168.1.50', 'Bar', '80', 'an address is not a printer''s number'),
               ('net:', 'Bar', '80', 'an empty number'), ('usb:/dev/usb/lp0', 'Bar', '80', 'a device''s place is not its number'),
               (E'net:00:11:62:aa:bb:09\n', 'Bar', '80', 'a line break in the number'), ('net:' || repeat('a', 97), 'Bar', '80', 'a number of 101 letters'),
               ('net:00:11:62:aa:bb:09', '   ', '80', 'an empty name'), ('net:00:11:62:aa:bb:09', NULL, '80', 'no name'),
               ('net:00:11:62:aa:bb:09', repeat('x', 61), '80', 'a name of 61 letters'), ('net:00:11:62:aa:bb:09', 'Bar', '57', 'paper of 57 mm'),
               ('net:00:11:62:aa:bb:09', 'Bar', NULL, 'no paper'), ('net:00:11:62:aa:bb:09', 'Bar', '100000', 'paper of 100 m')) v(hw, name, mm, why);
SELECT atk.refused(atk.owner(901), $$SELECT public.set_printer('net:00:11:62:aa:bb:09', 'cashier', 80)$$, 'PRINTER_NAME_TAKEN', 'R03 a new printer with a name in use');
SELECT atk.refused(atk.owner(901), $$SELECT public.set_printer('net:00:11:62:aa:bb:01', 'Cashier', 80)$$, 'PRINTER_NAME_TAKEN', 'R03 a rename to a name in use');

-- R04 the sections: only this business's printer and section; a second tap is one row and one Log row
SELECT atk.allowed(atk.owner(901), format('SELECT public.set_menu_printer(5000, %s)', :kitchen), 'R04 the kitchen section prints on it');
SELECT is((SELECT count(*) FROM public.menu_printer WHERE id_business = 901 AND id_menu = 5000 AND id_printer = :kitchen), 1::bigint, 'R04 saved');
SELECT count(*) AS logs FROM public.log WHERE id_business = 901 \gset
SELECT atk.allowed(atk.owner(901), format('SELECT public.set_menu_printer(5000, %s)', :kitchen), 'R04 the same again');
SELECT is((SELECT count(*) FROM public.log WHERE id_business = 901), :logs::bigint, 'R04 changes and logs nothing');
SELECT atk.refused(atk.owner(901), 'SELECT public.set_menu_printer(5000, 999999)', 'NOT_FOUND', 'R04 a printer that does not exist');
SELECT atk.refused(atk.owner(901), format('SELECT public.set_menu_printer(999999, %s)', :kitchen), 'NOT_FOUND', 'R04 a section that does not exist');
SELECT atk.refused(atk.owner(901), 'SELECT public.set_menu_printer(5000, NULL)', 'NOT_FOUND', 'R04 no printer');
-- another business's printer: 902's newest printer has a number 901 does not
SELECT (atk.val(atk.owner(902), $$SELECT public.set_printer('net:00:11:62:aa:bb:77', 'Bar', 80)$$) ->> 'id')::bigint AS theirs \gset
SELECT is((SELECT count(*) FROM public.printer WHERE id_business = 901 AND id = :theirs), 0::bigint, 'R04 setup: 901 has no printer of that number');
SELECT atk.refused(atk.owner(901), format('SELECT public.set_menu_printer(5000, %s)', :theirs), 'NOT_FOUND', 'R04 902''s printer');
SELECT atk.refused(atk.owner(901), format('SELECT public.remove_printer(%s)', :theirs), 'NOT_FOUND', 'R04 902''s printer is not 901''s to forget');
SELECT is((SELECT count(*) FROM jsonb_array_elements(atk.val(atk.owner(901), $$SELECT public.list_printers('name', false, 0)$$) -> 'rows')), 2::bigint, 'R04 901 sees its own two only');

-- R05 the table holds the rules itself (DATABASE IS THE GATE): the bad rows straight into the tables
SELECT throws_ok(format('INSERT INTO public.printer (id_business, hardware_id, name, paper_mm) VALUES (901, %L, %L, %s)', hw, name, mm), code, NULL, 'R05 ' || why)
  FROM (VALUES ('192.168.1.50', 'Bar', 80, '23514', 'an address'), ('net:1', '', 80, '23514', 'an empty name'), ('net:1', ' Bar', 80, '23514', 'a space first'),
               ('net:1', 'Bar', 70, '23514', 'a paper no printer has'), ('net:1', 'cashier', 80, '23505', 'a name in use'),
               ('net:00:11:62:aa:bb:01', 'Bar', 80, '23505', 'the same printer twice')) v(hw, name, mm, code, why);
SELECT throws_ok('INSERT INTO public.menu_printer (id_business, id_menu, printer_name) VALUES (901, 5000, ''192.168.1.50'')', '23514', NULL, 'R05 a section on an address, the way it was before 0208');
SELECT throws_ok(format('INSERT INTO public.menu_printer (id_business, id_menu, id_printer) VALUES (901, 5000, %s)', :theirs), '23503', NULL, 'R05 a section on 902''s printer');
SELECT throws_ok(format('DELETE FROM public.printer WHERE id_business = 901 AND id = %s', :kitchen), '23503', NULL, 'R05 a printer that still prints a section is never just gone');
SELECT is(atk.run(atk.owner(901), 'SELECT count(*) FROM public.printer'), '42501', 'R05 no login reads the table itself');

-- R06 "Forget it": the printer and its sections in one step; its dishes are then no printer problem and no job
SELECT atk.allowed(atk.owner(901), format('SELECT public.remove_printer(%s)', :kitchen), 'R06 forgotten');
SELECT is((SELECT count(*) FROM public.menu_printer WHERE id_business = 901 AND id_printer = :kitchen) + (SELECT count(*) FROM public.printer WHERE id_business = 901 AND id = :kitchen),
  0::bigint, 'R06 with its sections');
SELECT is((SELECT count(*) FROM public.printer WHERE id_business = 902), 2::bigint, 'R06 902''s printers are untouched');
SELECT atk.refused(atk.owner(901), format('SELECT public.remove_printer(%s)', :kitchen), 'NOT_FOUND', 'R06 a second time');

-- R07 GUARD: every synced table has both guards, so a new one (as printer was) is never half registered: without the
-- guard the shop PC's first copy leaves it out (its sync trigger is only on the shop PC: 70_sync.sql checks it)
SELECT is((SELECT string_agg(c.relname, ', ' ORDER BY c.relname) FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r'
   AND (SELECT count(*) FROM pg_trigger t WHERE t.tgrelid = c.oid AND t.tgname IN ('trg_' || c.relname || '_mirror_guard', 'trg_' || c.relname || '_block_on_lockdown')) = 1),
  NULL, 'R07 a table with one of the two guards has the other');

SELECT * FROM finish();
ROLLBACK;
