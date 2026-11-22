-- create_place(p_request_key uuid, p_number integer, p_characters text DEFAULT NULL) RETURNS jsonb   [K]
--
-- RUNS ON:   both
-- PURPOSE:   Adds a table, room, counter spot or clinic room.
-- INPUTS:    p_request_key; its number; an optional short label ("A12")
-- OUTPUT:    {"id": the row}
-- TABLES:    place (insert), log
-- LOCKS:     business lock and staff row, request_key; the changed row FOR UPDATE
-- CHECKS:    permission 'manage_places'; number > 0 (INVALID_VALUE); label at most 10 characters (INVALID_VALUE)
-- CALLED BY: floor / rooms page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, INVALID_VALUE, REQUEST_KEY_*

CREATE FUNCTION public.create_place(p_request_key uuid, p_number integer, p_characters text DEFAULT NULL)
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
  INSERT INTO public.place (id_business, number, characters) VALUES (l.o_id_business, p_number, NULLIF(p_characters, '')) RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'place', v_id, 'insert', pg_catalog.jsonb_build_object('number', p_number, 'characters', p_characters), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;
ALTER FUNCTION public.create_place(uuid, integer, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.create_place(uuid, integer, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_place(uuid, integer, text) TO authenticated;
