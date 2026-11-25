-- 0104_costs_read_needs_permission
--
-- RUNS ON: both
-- WHAT:    COST READ RULE (part of the FINANCE READ RULE): logins no longer read the cost and profit columns from the
--          tables: product_finish.cost / cost_base / total_cost, reservation_order.price_buy, reservation.profit /
--          final_profit (column SELECT lists, every other column stays readable). product_prep, whose whole row is a
--          cost, is read only by the owner, view_reports and manage_menu. New read_costs(kind, ids) gives the costs of
--          rows a screen already shows: batches to the owner, view_reports and receive_stock; lines and bills to the
--          owner and view_reports.
-- WHY:     Owner's decision, 2026-11-24 (audit round 10, finding 1). The FINANCE READ RULE hid the invoices from staff
--          without a money permission, but every active staff member still read the same numbers from the batches,
--          the order lines and the bills. Example: Ali, a dishwasher with no permission, read that cola costs Riva 750
--          a can and what every bill and every day earned.
--          A column added to these three tables later is added to their SELECT list in the same migration (a column
--          grant does not cover new columns), like the CUSTOMER NAME READ RULE.
-- MATCHES: sql/rpc/read_costs.sql, sql/tables/product_finish.sql, sql/tables/product_prep.sql, sql/tables/reservation.sql,
--          sql/tables/reservation_order.sql; sql/RULES.md FINANCE READ RULE (COST READ RULE)

REVOKE SELECT ON public.product_finish, public.reservation, public.reservation_order FROM authenticated;
GRANT SELECT (id, id_business, id_product, source, id_invoice, quantity, item_left, expiry_date, created_at)
  ON public.product_finish TO authenticated;
GRANT SELECT (id, id_business, order_type, id_place, id_booking, total, final_total, paid, is_paid, is_discharged, discharged_at,
              join_token, created_at, updated_at)
  ON public.reservation TO authenticated;
GRANT SELECT (id, id_business, id_reservation, id_product, quantity, price_sell, note, customer_number, id_staff, id_customer,
              id_product_prep, id_product_finish, parent_order_id, is_printed, id_menu, is_done, is_deleted, deleted_at, is_wasted,
              deleted_by_staff, id_reservation_order_pending, id_reservation_gift_receiver, created_at, updated_at)
  ON public.reservation_order TO authenticated;

ALTER POLICY product_prep_staff_read ON public.product_prep
  USING (id_business = (SELECT public.fn_rls_staff_business_with(ARRAY['view_reports', 'manage_menu'])));

-- rpc/read_costs.sql
CREATE FUNCTION public.read_costs(p_kind text, p_ids bigint[])
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_codes text[];
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL);
  v_codes := CASE p_kind WHEN 'batch' THEN ARRAY['view_reports', 'receive_stock'] WHEN 'line' THEN ARRAY['view_reports']
                         WHEN 'bill' THEN ARRAY['view_reports'] END;
  IF v_codes IS NULL OR p_ids IS NULL OR pg_catalog.cardinality(p_ids) NOT BETWEEN 1 AND 1000 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'say batch, line or bill, and give 1 to 1000 ids', NULL, NULL);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.unnest(v_codes) c WHERE public.fn_has_permission(l.o_id_business, l.o_id_staff, c)) THEN
    PERFORM public.fn_raise('NO_PERMISSION', pg_catalog.format('permission %s needed', pg_catalog.array_to_string(v_codes, ' or ')),
      'staff', l.o_id_staff);
  END IF;
  RETURN COALESCE(CASE p_kind
    WHEN 'batch' THEN (SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', id, 'cost', cost, 'cost_base', cost_base,
                         'total_cost', total_cost) ORDER BY id)
                         FROM public.product_finish WHERE id_business = l.o_id_business AND id = ANY (p_ids))
    WHEN 'line'  THEN (SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', id, 'price_buy', price_buy) ORDER BY id)
                         FROM public.reservation_order WHERE id_business = l.o_id_business AND id = ANY (p_ids))
    ELSE              (SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', id, 'profit', profit, 'final_profit', final_profit) ORDER BY id)
                         FROM public.reservation WHERE id_business = l.o_id_business AND id = ANY (p_ids))
  END, '[]'::jsonb);
END
$$;
ALTER FUNCTION public.read_costs(text, bigint[]) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.read_costs(text, bigint[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.read_costs(text, bigint[]) TO authenticated;
