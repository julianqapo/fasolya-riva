-- set_product_barcode(p_id_product bigint, p_barcode text) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Gives a product its barcode, changes it or clears it (product.barcode, 0323), from the Menu page's product
--            window. Why: a barcode is saved by scanning it on a supplier's paper (fn_receive_lines), which never replaces
--            one already there (PRODUCT_HAS_BARCODE); a code scanned onto the wrong product must still be put right
--            somewhere. Example: the water bottle's code was scanned onto the cola; the owner clears it on the cola.
-- INPUTS:    the product; the barcode (3 to 64 letters, digits, dot, hyphen or underscore), or NULL / empty to clear
-- OUTPUT:    {"id": the product, "barcode": the code or null}
-- TABLES:    product (update), log
-- LOCKS:     business lock and staff row (fn_staff_login); the product FOR UPDATE (LOCK BEFORE READ)
-- CHECKS:    permission 'manage_menu'; the product in this business and not removed (NOT_FOUND); the format
--            (BARCODE_INVALID); on no other product in use (BARCODE_TAKEN). The table holds both (product_barcode_format,
--            product_barcode_key). The same code again changes nothing and writes no Log row
-- CALLED BY: staff app, Menu page (the product window)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff from the login, never from inputs (RPC ONLY RULE).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, BARCODE_INVALID, BARCODE_TAKEN

CREATE FUNCTION public.set_product_barcode(p_id_product bigint, p_barcode text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_old text; v_new text := NULLIF(pg_catalog.btrim(p_barcode), '');
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');
  IF v_new IS NOT NULL AND v_new !~ '^[0-9A-Za-z._-]{3,64}$' THEN
    PERFORM public.fn_raise('BARCODE_INVALID', 'a barcode is 3 to 64 letters or digits', 'product', p_id_product);
  END IF;
  SELECT p.barcode INTO v_old FROM public.product p
   WHERE p.id_business = l.o_id_business AND p.id = p_id_product AND NOT p.is_deleted FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('product %s not found', p_id_product), 'product', p_id_product); END IF;
  IF v_old IS NOT DISTINCT FROM v_new THEN RETURN pg_catalog.jsonb_build_object('id', p_id_product, 'barcode', v_new); END IF;
  IF v_new IS NOT NULL THEN
    PERFORM 1 FROM public.product WHERE id_business = l.o_id_business AND barcode = v_new AND NOT is_deleted AND id <> p_id_product;
    IF FOUND THEN PERFORM public.fn_raise('BARCODE_TAKEN', 'another product has this barcode', 'product', p_id_product); END IF;
  END IF;
  BEGIN
    UPDATE public.product SET barcode = v_new WHERE id_business = l.o_id_business AND id = p_id_product;
  EXCEPTION WHEN unique_violation THEN   -- another tablet gave the code to another product in the same second
    PERFORM public.fn_raise('BARCODE_TAKEN', 'another product has this barcode', 'product', p_id_product);
  END;
  PERFORM public.fn_log(l.o_id_business, 'product', p_id_product, 'update',
    pg_catalog.jsonb_build_object('old_value', pg_catalog.jsonb_build_object('barcode', v_old), 'barcode', v_new), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', p_id_product, 'barcode', v_new);
END
$$;
ALTER FUNCTION public.set_product_barcode(bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_product_barcode(bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_product_barcode(bigint, text) TO authenticated;
