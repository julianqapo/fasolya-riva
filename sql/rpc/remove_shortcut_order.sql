-- remove_shortcut_order(p_id_shortcut_order bigint) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Deletes a saved quick note (hard delete on the SOFT-DELETE RULE's list).
-- INPUTS:    the note
-- OUTPUT:    {"id": the row}
-- TABLES:    shortcut_order (delete), log
-- LOCKS:     business lock and staff row; the row is removed in one statement (DELETE … RETURNING)
-- CHECKS:    permission 'manage_menu'; the note is in this business (NOT_FOUND)
-- CALLED BY: settings
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND

CREATE FUNCTION public.remove_shortcut_order(p_id_shortcut_order bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');

  DELETE FROM public.shortcut_order WHERE id_business = l.o_id_business AND id = p_id_shortcut_order RETURNING id INTO v_id;
  IF v_id IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'note not found', 'shortcut_order', p_id_shortcut_order); END IF;
  PERFORM public.fn_log(l.o_id_business, 'shortcut_order', v_id, 'delete', '{}'::jsonb, l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.remove_shortcut_order(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.remove_shortcut_order(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.remove_shortcut_order(bigint) TO authenticated;
