-- 0075_one_owner_per_business
--
-- RUNS ON: both
-- WHAT:    staff gets UNIQUE (id_business) WHERE is_admin: one owner row per business, held by the table (OWNER ROW RULE,
--          DATABASE IS THE GATE RULE). Before the index: any business with more than one owner row keeps only the oldest
--          (the lowest id, the one registration made) as owner; the others become normal staff (SAFE CONSTRAINT RULE: a
--          new UNIQUE first repairs the rows that break it). The repair runs with the table's own triggers off, because
--          trg_staff_admin_update refuses any change of is_admin; both servers repair the same rows the same way.
-- WHY:     The owner triggers skip during a sync push, so only the table can stop a pushed second owner row. Example: a
--          buggy or forged push gives Riva's business a second is_admin row; her login then gets either staff id at
--          random. With the index the push is refused.
--          Synced table: the functions have refused a second owner since the first release (trg_staff_admin_insert), so no
--          shop can save one, and the table rule comes in this update (SAFE CONSTRAINT RULE).
-- MATCHES: sql/tables/staff.sql, sql/RULES.md OWNER ROW RULE

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.staff WHERE is_admin GROUP BY id_business HAVING count(*) > 1) THEN
    ALTER TABLE public.staff DISABLE TRIGGER USER;
    UPDATE public.staff s SET is_admin = false
     WHERE s.is_admin AND s.id > (SELECT min(o.id) FROM public.staff o WHERE o.id_business = s.id_business AND o.is_admin);
    ALTER TABLE public.staff ENABLE TRIGGER USER;
  END IF;
END $$;
CREATE UNIQUE INDEX staff_one_owner_idx ON public.staff (id_business) WHERE is_admin;
