-- fn_product_img_cap() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  At most 3 photos per product.
-- KIND:     GUARD
-- ATTACHED: trg_product_img_cap BEFORE INSERT ON product_img FOR EACH ROW
-- TABLES:   product (lock), product_img (read)
-- LOCKS:    the product row FOR UPDATE, so two uploads at once cannot both pass
-- ERRORS:   MAX_IMAGES.

CREATE FUNCTION public.fn_product_img_cap()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM 1 FROM public.product WHERE id_business = NEW.id_business AND id = NEW.id_product FOR UPDATE;
  IF (SELECT pg_catalog.count(*) FROM public.product_img WHERE id_business = NEW.id_business AND id_product = NEW.id_product) >= 3 THEN
    PERFORM public.fn_raise('MAX_IMAGES', pg_catalog.format('product %s already has 3 images', NEW.id_product), 'product', NEW.id_product);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_product_img_cap() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_img_cap() FROM PUBLIC;

CREATE TRIGGER trg_product_img_cap BEFORE INSERT ON public.product_img
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_product_img_cap();
