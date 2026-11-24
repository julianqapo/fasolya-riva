-- 0084_place_number_unique
--
-- RUNS ON: both
-- WHAT:    PLACE NUMBER RULE, step 2: the place table itself refuses a second place in use with the same number and label,
--          ignoring capitals: UNIQUE index place_number_key on (id_business, number, lower(label)) WHERE NOT is_deleted.
--          First, as the SAFE CONSTRAINT RULE asks for a new UNIQUE, every duplicate is renamed: in each group the oldest
--          place (lowest id) keeps its label, each other one gets the label 'd' + its id (so nothing is lost and the owner
--          can rename it). The rename is the same on both servers, so the cloud copy and the local server end up equal; the
--          row triggers are off for those few rows only (the read-only guard of a hybrid business's cloud copy would refuse
--          the cloud's own repair, and the local queue needs no row: both sides rename the same way).
-- WHY:     Since 0076 the functions refuse it, but a bug in a future function or a wrong sync push could still save a second
--          "table 5": the kitchen ticket and the "table 5's order didn't print" alert then point to two tables, and food
--          goes to the wrong one. This is the SAFE CONSTRAINT RULE's second update, after 0076. Done now (owner,
--          2026-11-23) because no shop runs yet, so no shop can still be on a version before 0076.
-- MATCHES: sql/tables/place.sql; pending-issues.md #1 (removed)

ALTER TABLE public.place DISABLE TRIGGER USER;
UPDATE public.place p SET characters = 'd' || p.id
  FROM (SELECT id_business, id, pg_catalog.row_number() OVER (PARTITION BY id_business, number, pg_catalog.lower(COALESCE(characters, ''))
                                                              ORDER BY id) AS n
          FROM public.place WHERE NOT is_deleted) d
 WHERE d.id_business = p.id_business AND d.id = p.id AND d.n > 1;
ALTER TABLE public.place ENABLE TRIGGER USER;

CREATE UNIQUE INDEX place_number_key ON public.place (id_business, number, pg_catalog.lower(COALESCE(characters, '')))
  WHERE NOT is_deleted;
