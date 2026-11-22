-- fn_product_price_history() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  Every price set is appended to product_price_history.
-- KIND:     COMPUTE
-- ATTACHED: trg_product_price_history AFTER INSERT OR UPDATE ON product_price FOR EACH ROW
-- TABLES:   product_price_history (insert)
-- LOCKS:    none
-- ERRORS:   none of its own.

CREATE FUNCTION public.fn_product_price_history()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.product_price_history (id_business, id_product, price, id_staff, changed_at)
  VALUES (NEW.id_business, NEW.id_product, NEW.price, NEW.updated_by_staff, pg_catalog.now());
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_product_price_history() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_price_history() FROM PUBLIC;

CREATE TRIGGER trg_product_price_history AFTER INSERT OR UPDATE ON public.product_price
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_product_price_history();
