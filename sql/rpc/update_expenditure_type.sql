-- update_expenditure_type(p_id_expenditure_type bigint, p_name text, p_is_deleted boolean) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Renames or removes a kind of expense (soft delete).
-- INPUTS:    the type; its name; removed
-- OUTPUT:    {"id": the row}
-- TABLES:    expenditure_type (update), log
-- LOCKS:     business lock and staff row; the row is changed in one statement (UPDATE … RETURNING)
-- CHECKS:    permission 'expenses'; type in this business (NOT_FOUND); a valid name not used by another active type (INVALID_VALUE)
-- CALLED BY: expenses page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, INVALID_VALUE

CREATE FUNCTION public.update_expenditure_type(p_id_expenditure_type bigint, p_name text, p_is_deleted boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('expenses');

  IF pg_catalog.char_length(pg_catalog.btrim(COALESCE(p_name, ''))) NOT BETWEEN 1 AND 200
     OR EXISTS (SELECT 1 FROM public.expenditure_type WHERE id_business = l.o_id_business AND name = pg_catalog.btrim(p_name)
                  AND NOT is_deleted AND id <> p_id_expenditure_type) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a name of 1 to 200 characters, not used by another type', NULL, NULL);
  END IF;
  UPDATE public.expenditure_type SET name = pg_catalog.btrim(p_name), is_deleted = COALESCE(p_is_deleted, is_deleted) OR is_deleted,
         deleted_at = CASE WHEN COALESCE(p_is_deleted, is_deleted) OR is_deleted THEN COALESCE(deleted_at, pg_catalog.now()) END
   WHERE id_business = l.o_id_business AND id = p_id_expenditure_type RETURNING id INTO v_id;
  IF v_id IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'expense type not found', 'expenditure_type', p_id_expenditure_type); END IF;
  PERFORM public.fn_log(l.o_id_business, 'expenditure_type', v_id, 'update', pg_catalog.jsonb_build_object('name', p_name, 'is_deleted', p_is_deleted), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.update_expenditure_type(bigint, text, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.update_expenditure_type(bigint, text, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_expenditure_type(bigint, text, boolean) TO authenticated;
