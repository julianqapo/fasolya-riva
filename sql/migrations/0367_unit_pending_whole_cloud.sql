-- 0367_unit_pending_whole_cloud
--
-- RUNS ON: cloud
-- WHAT:    UNIT RULE (owner, 2026-12-16), the cloud last step: a pending online line of a piece
--          product refuses a fractional quantity (fn_quantity_whole_piece, QUANTITY_WHOLE, made
--          by 0366), whoever sends it.
-- WHY:     reservation_order_pending exists only on the cloud, so its trigger cannot be attached
--          by a migration that also runs on the local server.
-- SAFE:    sync pushes skip the guard, as on the other tables (0366); a fractional line already
--          waiting stays until it is approved or cancelled.
-- MATCHES: sql/triggers/fn_quantity_whole_piece.sql
-- TESTS:   sql_test/attack/112_unit_whole_piece.sql

CREATE TRIGGER trg_reservation_order_pending_quantity_whole BEFORE INSERT OR UPDATE OF quantity
  ON public.reservation_order_pending
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_quantity_whole_piece();
