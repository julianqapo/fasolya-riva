-- update_place(p_id_place bigint, p_number integer, p_characters text, p_status public.place_status, p_is_deleted boolean) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Changes a place's number or label, closes it for repair (not_available) or removes it (soft delete).
--            A place with an open bill cannot be closed or removed until its guests leave.
-- INPUTS:    the place; its number, label, status, removed
-- OUTPUT:    {"id": the row}
-- TABLES:    place (update), reservation (read), log
-- LOCKS:     business lock and staff row; the changed row FOR UPDATE
-- CHECKS:    permission 'manage_places'; place in this business (NOT_FOUND); valid values (INVALID_VALUE); no open bill when closing or removing
--            (PLACE_TAKEN); a removed place is never brought back (INVALID_VALUE); no other place in use with the same number and
--            label, ignoring capitals (PLACE_NUMBER_TAKEN, PLACE NUMBER RULE)
-- CALLED BY: floor / rooms page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, INVALID_VALUE, PLACE_TAKEN, PLACE_NUMBER_TAKEN

CREATE FUNCTION public.update_place(p_id_place bigint, p_number integer, p_characters text, p_status public.place_status, p_is_deleted boolean)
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
ALTER FUNCTION public.update_place(bigint, integer, text, public.place_status, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.update_place(bigint, integer, text, public.place_status, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_place(bigint, integer, text, public.place_status, boolean) TO authenticated;
