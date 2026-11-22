-- add_shortcut_order(p_shortcut text) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Saves a quick note for order lines ("no onion").
-- INPUTS:    the note text
-- OUTPUT:    {"id": the row}
-- TABLES:    shortcut_order (insert), log
-- LOCKS:     business lock and staff row; the UNIQUE (business, text) rule
-- CHECKS:    permission 'manage_menu'; 1–100 characters (INVALID_VALUE); a note already saved is returned
-- CALLED BY: settings
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, INVALID_VALUE

CREATE FUNCTION public.add_shortcut_order(p_shortcut text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');

  IF pg_catalog.char_length(pg_catalog.btrim(COALESCE(p_shortcut, ''))) NOT BETWEEN 1 AND 100 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a note is 1 to 100 characters', NULL, NULL);
  END IF;
  INSERT INTO public.shortcut_order (id_business, shortcut) VALUES (l.o_id_business, pg_catalog.btrim(p_shortcut))
  ON CONFLICT (id_business, shortcut) DO UPDATE SET shortcut = EXCLUDED.shortcut RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'shortcut_order', v_id, 'insert', pg_catalog.jsonb_build_object('shortcut', p_shortcut), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.add_shortcut_order(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.add_shortcut_order(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.add_shortcut_order(text) TO authenticated;
