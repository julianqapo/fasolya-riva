-- record_return_to_supplier(p_request_key uuid, p_id_product_finish bigint, p_quantity numeric, p_note text DEFAULT NULL) RETURNS jsonb   [K]
--
-- RUNS ON:   both
-- PURPOSE:   Records stock that left the batch staff chose: given back to the supplier (lowers that invoice) (fn_record_movement).
-- INPUTS:    p_request_key; the batch staff physically found; how many; a note
-- OUTPUT:    {"id": the movement}
-- TABLES:    see fn_record_movement
-- LOCKS:     see fn_record_movement
-- CHECKS:    see fn_record_movement
-- CALLED BY: a supplier's page, on an invoice's line (owner, 2026-12-19: no longer Inventory)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    those of fn_record_movement, and OVERPAY when its invoice is paid more than it would come to: the
--            supplier's refund first (trg_invoice_paid_above_total, 0254), SUPPLIER_REMOVED (an invoice of a removed supplier, by the table: 0259)

CREATE FUNCTION public.record_return_to_supplier(p_request_key uuid, p_id_product_finish bigint, p_quantity numeric, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT public.fn_record_movement('record_return_to_supplier', 'returned_to_supplier', p_request_key, p_id_product_finish, p_quantity, p_note)
$$;
ALTER FUNCTION public.record_return_to_supplier(uuid, bigint, numeric, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.record_return_to_supplier(uuid, bigint, numeric, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_return_to_supplier(uuid, bigint, numeric, text) TO authenticated;
