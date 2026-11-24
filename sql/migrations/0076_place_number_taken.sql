-- 0076_place_number_taken
--
-- RUNS ON: both
-- WHAT:    create_place and update_place refuse a place whose number and label (ignoring capitals) are already used by
--          another place in use: PLACE_NUMBER_TAKEN (PLACE NUMBER RULE, sql/tables/place.sql). Removed places do not count.
-- WHY:     Two "table 5"s: the kitchen ticket and the printer alert name a table staff cannot tell apart, and food goes to
--          the wrong one. place is synced, so this update only makes the functions refuse; the table's UNIQUE rule comes
--          in a later update (SAFE CONSTRAINT RULE, pending-issues.md), so no shop still on the old version is stopped by it.
-- MATCHES: sql/rpc/create_place.sql, sql/rpc/update_place.sql, sql/tables/place.sql

-- rpc/create_place.sql
CREATE OR REPLACE FUNCTION public.create_place(p_request_key uuid, p_number integer, p_characters text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_places');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'create_place', pg_catalog.jsonb_build_object('n', p_number, 'c', p_characters));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;

  IF p_number IS NULL OR p_number <= 0 OR pg_catalog.char_length(COALESCE(p_characters, '')) > 10 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a number above 0 and a label of at most 10 characters', NULL, NULL);
  END IF;
  -- PLACE NUMBER RULE: no two places in use with the same number and label (the business lock, taken by the login check, makes
  -- two tablets adding "table 5" at once wait for each other)
  IF EXISTS (SELECT 1 FROM public.place WHERE id_business = l.o_id_business AND NOT is_deleted AND number = p_number
              AND pg_catalog.lower(COALESCE(characters, '')) = pg_catalog.lower(COALESCE(NULLIF(p_characters, ''), ''))) THEN
    PERFORM public.fn_raise('PLACE_NUMBER_TAKEN', pg_catalog.format('there is already a place %s %s', p_number, COALESCE(p_characters, '')), 'place', NULL);
  END IF;
  INSERT INTO public.place (id_business, number, characters) VALUES (l.o_id_business, p_number, NULLIF(p_characters, '')) RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'place', v_id, 'insert', pg_catalog.jsonb_build_object('number', p_number, 'characters', p_characters), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;

-- rpc/update_place.sql
CREATE OR REPLACE FUNCTION public.update_place(p_id_place bigint, p_number integer, p_characters text, p_status public.place_status, p_is_deleted boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_places');

  SELECT pg_catalog.to_jsonb(p) INTO v_old FROM public.place p WHERE p.id_business = l.o_id_business AND p.id = p_id_place FOR UPDATE;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('place %s not found', p_id_place), 'place', p_id_place); END IF;
  IF p_number IS NULL OR p_number <= 0 OR pg_catalog.char_length(COALESCE(p_characters, '')) > 10 OR p_status IS NULL
     OR ((v_old ->> 'is_deleted')::boolean AND NOT COALESCE(p_is_deleted, true)) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'check the number, label and status; a removed place is not brought back', 'place', p_id_place);
  END IF;
  IF (p_status = 'not_available' OR COALESCE(p_is_deleted, false))
     AND EXISTS (SELECT 1 FROM public.reservation WHERE id_business = l.o_id_business AND id_place = p_id_place AND NOT is_discharged) THEN
    PERFORM public.fn_raise('PLACE_TAKEN', 'close or move the open bill on this place first', 'place', p_id_place);
  END IF;
  -- PLACE NUMBER RULE: a place that stays in use may not take the number and label of another one
  IF NOT COALESCE(p_is_deleted, false) AND EXISTS (SELECT 1 FROM public.place WHERE id_business = l.o_id_business AND NOT is_deleted
       AND id <> p_id_place AND number = p_number
       AND pg_catalog.lower(COALESCE(characters, '')) = pg_catalog.lower(COALESCE(NULLIF(p_characters, ''), ''))) THEN
    PERFORM public.fn_raise('PLACE_NUMBER_TAKEN', pg_catalog.format('there is already a place %s %s', p_number, COALESCE(p_characters, '')), 'place', p_id_place);
  END IF;
  UPDATE public.place SET number = p_number, characters = NULLIF(p_characters, ''), status = p_status,
         is_deleted = COALESCE(p_is_deleted, is_deleted), deleted_at = CASE WHEN COALESCE(p_is_deleted, is_deleted) THEN COALESCE(deleted_at, pg_catalog.now()) END
   WHERE id_business = l.o_id_business AND id = p_id_place;
  v_id := p_id_place;
  PERFORM public.fn_log(l.o_id_business, 'place', v_id, 'update', pg_catalog.jsonb_build_object('old_value', v_old, 'status', p_status, 'is_deleted', p_is_deleted), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
