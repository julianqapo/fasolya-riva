-- 0365_unit_pending_cloud
--
-- RUNS ON: cloud
-- WHAT:    UNIT RULE (owner, 2026-12-16), the cloud first step: a waiting online line of a gram
--          or millilitre product is scaled before 0366 turns the product into kilo or litre:
--          quantity divided by 1000, the shown price multiplied by 1000, so 500 g shown at 10 a
--          gram waits as 0.5 kg shown at 10,000 a kilo: the same amount, the same money.
-- WHY:     reservation_order_pending exists only on the cloud, and after 0366 no product says
--          gram or millilitre any more, so its lines must be scaled while the unit still says so.
-- SAFE:    the shown-price trigger keeps the old price on every update, so it is dropped for
--          the scaling and put back exactly. A line already approved is a bill line; 0366
--          scales those.
-- MATCHES: sql/tables/product.sql
-- TESTS:   sql_test/attack/112_unit_whole_piece.sql

DROP TRIGGER IF EXISTS trg_reservation_order_pending_price ON public.reservation_order_pending;
UPDATE public.reservation_order_pending o
   SET quantity = o.quantity / 1000, price_shown = o.price_shown * 1000
  FROM public.product p
 WHERE p.id_business = o.id_business AND p.id = o.id_product
   AND p.unit IN ('g', 'ml');
CREATE TRIGGER trg_reservation_order_pending_price BEFORE INSERT OR UPDATE ON public.reservation_order_pending
  FOR EACH ROW EXECUTE FUNCTION public.fn_reservation_order_pending_price();
