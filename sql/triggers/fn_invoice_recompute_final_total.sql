-- fn_invoice_recompute_final_total() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  An invoice's final_total = its total after its discount, and final_total_base = that at the
--           invoice's own rate. Runs when the goods change (A) or the discount changes (B).
-- KIND:     COMPUTE
-- ATTACHED: A: trg_invoice_recompute_final_total AFTER UPDATE ON invoice WHEN total changes;
--           B: trg_invoice_discount_recompute AFTER INSERT OR UPDATE OR DELETE ON invoice_discount
-- TABLES:   invoice (lock, update), invoice_discount, currency (read)
-- LOCKS:    the invoice row FOR UPDATE
-- ERRORS:   none.

CREATE FUNCTION public.fn_invoice_recompute_final_total()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_biz bigint; v_inv bigint; i public.invoice%ROWTYPE; dsc public.invoice_discount%ROWTYPE;
  v_final bigint; v_inv_dec integer; v_base_dec integer;
BEGIN
  IF TG_TABLE_NAME = 'invoice' THEN v_biz := NEW.id_business; v_inv := NEW.id;
  ELSIF TG_OP = 'DELETE' THEN v_biz := OLD.id_business; v_inv := OLD.id_invoice;
  ELSE v_biz := NEW.id_business; v_inv := NEW.id_invoice;
  END IF;
  SELECT * INTO i FROM public.invoice WHERE id_business = v_biz AND id = v_inv FOR UPDATE;
  SELECT * INTO dsc FROM public.invoice_discount WHERE id_business = v_biz AND id_invoice = v_inv;
  v_final := public.discount_applied(i.total, dsc.type, dsc.value);
  SELECT ci.decimal_places, cb.decimal_places INTO v_inv_dec, v_base_dec
    FROM public.currency ci JOIN public.currency cb ON cb.id_business = ci.id_business AND cb.is_base
   WHERE ci.id_business = v_biz AND ci.id = i.id_currency;
  UPDATE public.invoice SET final_total = v_final,
         final_total_base = public.fn_to_base(v_final, i.exchange_rate, v_inv_dec, v_base_dec)
   WHERE id_business = v_biz AND id = v_inv;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_invoice_recompute_final_total() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_invoice_recompute_final_total() FROM PUBLIC;

CREATE TRIGGER trg_invoice_recompute_final_total AFTER UPDATE ON public.invoice
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (OLD.total IS DISTINCT FROM NEW.total)) EXECUTE FUNCTION public.fn_invoice_recompute_final_total();
CREATE TRIGGER trg_invoice_discount_recompute AFTER INSERT OR UPDATE OR DELETE ON public.invoice_discount
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_invoice_recompute_final_total();
