-- update_supplier(p_id_supplier bigint, p_name text, p_email text, p_is_active boolean, p_is_deleted boolean) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Changes or removes a supplier (soft delete: invoice history stays).
-- INPUTS:    the supplier; name, email, active, removed
-- OUTPUT:    {"id": the row}
-- TABLES:    supplier (update), log
-- LOCKS:     business lock and staff row; the changed row FOR UPDATE; on a removal, its business_supplier_summary rows FOR SHARE
-- CHECKS:    permission 'receive_stock'; supplier in this business (NOT_FOUND); a valid name (INVALID_VALUE); email not used by
--            another active supplier, capitals ignored (EMAIL_TAKEN, LOOK-ALIKE NAME RULE); a removed supplier is never brought back (INVALID_VALUE);
--            removed only with no money open with them (REMOVED SUPPLIER RULE, 0259: SUPPLIER_OWED while the business owes them,
--            SUPPLIER_OWES_US while they owe it; the table holds it too, trg_supplier_removed_owes_nothing)
-- CALLED BY: suppliers page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, INVALID_VALUE, EMAIL_TAKEN, SUPPLIER_OWED, SUPPLIER_OWES_US,
--            SUPPLIER_REMOVED (a removed supplier's name or email changed, by trigger: 0351)

CREATE FUNCTION public.update_supplier(p_id_supplier bigint, p_name text, p_email text, p_is_active boolean, p_is_deleted boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb; v_owed boolean; v_owes_us boolean;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('receive_stock');

  SELECT pg_catalog.to_jsonb(s) INTO v_old FROM public.supplier s WHERE s.id_business = l.o_id_business AND s.id = p_id_supplier FOR UPDATE;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('supplier %s not found', p_id_supplier), 'supplier', p_id_supplier); END IF;
  IF pg_catalog.char_length(pg_catalog.btrim(COALESCE(p_name, ''))) NOT BETWEEN 1 AND 200
     OR ((v_old ->> 'is_deleted')::boolean AND NOT COALESCE(p_is_deleted, true)) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a name is 1 to 200 characters; a removed supplier is not brought back', 'supplier', p_id_supplier);
  END IF;
  IF p_email IS NOT NULL AND EXISTS (SELECT 1 FROM public.supplier WHERE id_business = l.o_id_business AND pg_catalog.lower(email) = pg_catalog.lower(p_email)
       AND NOT is_deleted AND id <> p_id_supplier) THEN
    PERFORM public.fn_raise('EMAIL_TAKEN', 'another supplier has this email', 'supplier', p_id_supplier);
  END IF;
  -- REMOVED SUPPLIER RULE (0259): removed only with no money open with them, in any currency
  IF COALESCE(p_is_deleted, false) AND NOT (v_old ->> 'is_deleted')::boolean THEN
    PERFORM 1 FROM public.business_supplier_summary WHERE id_business = l.o_id_business AND id_supplier = p_id_supplier ORDER BY id_currency FOR SHARE;
    SELECT pg_catalog.bool_or(total_due > 0), pg_catalog.bool_or(total_due < 0) INTO v_owed, v_owes_us
      FROM public.business_supplier_summary WHERE id_business = l.o_id_business AND id_supplier = p_id_supplier;
    IF v_owed THEN
      PERFORM public.fn_raise('SUPPLIER_OWED', 'the business still owes this supplier; pay or write off first', 'supplier', p_id_supplier);
    ELSIF v_owes_us THEN
      PERFORM public.fn_raise('SUPPLIER_OWES_US', 'this supplier still owes money back; record their refund first', 'supplier', p_id_supplier);
    END IF;
  END IF;
  UPDATE public.supplier SET name = pg_catalog.btrim(p_name), email = NULLIF(p_email, ''), is_active = COALESCE(p_is_active, is_active) AND NOT COALESCE(p_is_deleted, is_deleted),
         is_deleted = COALESCE(p_is_deleted, is_deleted), deleted_at = CASE WHEN COALESCE(p_is_deleted, is_deleted) THEN COALESCE(deleted_at, pg_catalog.now()) END
   WHERE id_business = l.o_id_business AND id = p_id_supplier;
  v_id := p_id_supplier;
  PERFORM public.fn_log(l.o_id_business, 'supplier', v_id, 'update', pg_catalog.jsonb_build_object('old_value', v_old, 'name', p_name, 'is_deleted', p_is_deleted), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.update_supplier(bigint, text, text, boolean, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.update_supplier(bigint, text, text, boolean, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_supplier(bigint, text, text, boolean, boolean) TO authenticated;
