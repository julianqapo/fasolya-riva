-- 0198_staff_language
--
-- RUNS ON: both
-- WHAT:    staff.language: the app language a staff member chose ('en', 'ar', 'syr', 'ku'; NULL = never chosen, the
--          device keeps its own), and set_my_language to save it. The staff app saves it on every change and applies it
--          when the person signs in, as it does with color_mode.
-- WHY:     Owner, 2026-12-01: CLAUDE.md (CHOICES EVERYWHERE, REMEMBERED) says theme and language are saved on the account
--          once signed in, but only the look was. Staff share tablets. Example: Ahmad leaves the bar tablet in Arabic;
--          Hevi, who reads Kurdish, signs in next and had to find the language setting herself.
-- SAFE:    A new column that may be empty, so every existing row stays as it is. Its CHECK is NOT VALID (SAFE CONSTRAINT
--          RULE), though every old row is NULL and passes. A shop PC still on the version before has no such column: it
--          sends staff rows without it, and apply_sync_batch leaves it empty; it can never send a bad value. The nightly
--          comparison compares only the columns that PC has.
-- MATCHES: sql/tables/staff.sql, sql/rpc/set_my_language.sql

-- sql/tables/staff.sql
ALTER TABLE public.staff ADD COLUMN language varchar(3) NULL;
ALTER TABLE public.staff ADD CONSTRAINT staff_language_check CHECK (language IN ('en', 'ar', 'syr', 'ku')) NOT VALID;

-- sql/rpc/set_my_language.sql
CREATE FUNCTION public.set_my_language(p_language text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_id bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL);

  IF p_language IS NULL OR p_language NOT IN ('en', 'ar', 'syr', 'ku') THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose en, ar, syr or ku', 'staff', l.o_id_staff);
  END IF;
  UPDATE public.staff SET language = p_language WHERE id_business = l.o_id_business AND id = l.o_id_staff;
  v_id := l.o_id_staff;
  PERFORM public.fn_log(l.o_id_business, 'staff', v_id, 'update', pg_catalog.jsonb_build_object('language', p_language), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.set_my_language(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_my_language(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_my_language(text) TO authenticated;
