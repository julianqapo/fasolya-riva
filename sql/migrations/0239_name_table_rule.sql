-- 0239_name_table_rule
--
-- RUNS ON: both
-- WHAT:    The menu and product tables hold the name rule themselves: exactly en, ar, syr and ku, each a text of at most 120
--          characters (menu_name_valid_check, product_name_valid_check, through fn_name_valid). First every saved name that
--          breaks it is repaired: the four languages kept as text, cut at 120 characters, any other key dropped.
-- WHY:     THE DATABASE IS THE GATE: since 0193 only the four functions that write a name checked it, so a row written past
--          them (a future function that forgets the check) could still save a fifth key, a list or 100,000 characters.
--          Example: a name saved as {"en": {"x": 1}, …} shows "[object Object]" on the Menu page and the kitchen ticket.
-- SAFE:    The second step of the SAFE CONSTRAINT RULE for a synced table: the functions have refused a bad name since 0193,
--          so no shop PC writes one any more. The repair keeps every name's words (a text stays the same text, anything else
--          becomes its own written form), so a name that was filled stays filled (NAME FILLED RULE). The CHECKs are NOT VALID,
--          and every row breaking them was repaired just before, so a later price change or sale never fails on an old name.
-- MATCHES: sql/tables/menu.sql, sql/tables/product.sql, sql/rpc/fn_name_valid.sql

UPDATE public.menu SET name = pg_catalog.jsonb_build_object(
    'en', pg_catalog."left"(COALESCE(name ->> 'en', ''), 120), 'ar', pg_catalog."left"(COALESCE(name ->> 'ar', ''), 120),
    'syr', pg_catalog."left"(COALESCE(name ->> 'syr', ''), 120), 'ku', pg_catalog."left"(COALESCE(name ->> 'ku', ''), 120))
 WHERE NOT public.fn_name_valid(name);
UPDATE public.product SET name = pg_catalog.jsonb_build_object(
    'en', pg_catalog."left"(COALESCE(name ->> 'en', ''), 120), 'ar', pg_catalog."left"(COALESCE(name ->> 'ar', ''), 120),
    'syr', pg_catalog."left"(COALESCE(name ->> 'syr', ''), 120), 'ku', pg_catalog."left"(COALESCE(name ->> 'ku', ''), 120))
 WHERE NOT public.fn_name_valid(name);

ALTER TABLE public.menu ADD CONSTRAINT menu_name_valid_check CHECK (public.fn_name_valid(name)) NOT VALID;
ALTER TABLE public.product ADD CONSTRAINT product_name_valid_check CHECK (public.fn_name_valid(name)) NOT VALID;
