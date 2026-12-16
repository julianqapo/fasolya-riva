-- fn_quantity_whole_piece() RETURNS trigger
--
-- RUNS ON:   both
-- PURPOSE:   UNIT RULE (owner, 2026-12-16): piece is counted in whole numbers only. A quantity with a
--            fraction for a piece product is refused in the database, whoever sends it (the app, a
--            direct write, a future function). Kilo and litre (kg, l) keep fractions: 1.5 kg
--            of rice is normal. Why: 0.001 of a 150,000 phone billed as 0 and left 9.999 in stock
--            (the example the old rule, owner 2026-11-24, accepted; replaced 2026-12-16).
--            Sync pushes skip it (SYNC PUSH SESSION RULE, as fn_mirror_guard): a row already saved
--            on the local server must never stop the queue on the cloud; the local write was checked.
-- KIND:      GUARD
-- ATTACHED:  trg_product_finish_quantity_whole, trg_product_finish_movement_quantity_whole,
--            trg_reservation_order_quantity_whole BEFORE INSERT OR UPDATE OF quantity FOR EACH ROW;
--            on the cloud also trg_reservation_order_pending_quantity_whole (0367: the pending
--            table is cloud only, so its trigger is attached there, never on the local server)
-- TABLES:    product (read), product_finish (read, for a movement's product)
-- LOCKS:     none (the product row is held by the foreign key of the row being written)
-- ERRORS:    QUANTITY_WHOLE

CREATE FUNCTION public.fn_quantity_whole_piece()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_unit public.product_unit; v_id_product bigint;
BEGIN
  IF NEW.quantity = pg_catalog.trunc(NEW.quantity) THEN RETURN NEW; END IF;
  IF TG_TABLE_NAME = 'product_finish_movement' THEN
    SELECT id_product INTO v_id_product FROM public.product_finish
     WHERE id_business = NEW.id_business AND id = NEW.id_product_finish;
  ELSE
    v_id_product := NEW.id_product;
  END IF;
  SELECT unit INTO v_unit FROM public.product
   WHERE id_business = NEW.id_business AND id = v_id_product;
  IF v_unit = 'piece' THEN
    PERFORM public.fn_raise('QUANTITY_WHOLE',
      pg_catalog.format('a piece is counted in whole numbers, not %s', NEW.quantity),
      TG_TABLE_NAME, NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_quantity_whole_piece() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_quantity_whole_piece() FROM PUBLIC;

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['product_finish', 'product_finish_movement', 'reservation_order'] LOOP
    EXECUTE pg_catalog.format('CREATE TRIGGER trg_%1$s_quantity_whole BEFORE INSERT OR UPDATE OF quantity ON public.%1$I
      FOR EACH ROW WHEN (pg_catalog.current_setting(''app.sync_push'', true) IS DISTINCT FROM ''on'' OR CURRENT_USER <> ''fasolya_sync_apply''::name)
      EXECUTE FUNCTION public.fn_quantity_whole_piece()', t);
  END LOOP;
END $$;
