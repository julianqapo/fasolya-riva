-- read_costs(p_kind text, p_ids bigint[]) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   COST READ RULE (FINANCE READ RULE): the cost and profit columns are not readable from the tables by any login
--            (product_finish.cost / cost_base / total_cost, reservation_order.price_buy, reservation.profit / final_profit).
--            A screen that shows them (reports, a batch's cost on the stock screen) reads the rows from the table as usual
--            and then asks this function for the costs of those ids.
-- INPUTS:    p_kind  'batch' (product_finish ids), 'line' (reservation_order ids) or 'bill' (reservation ids)
--            p_ids   the ids the screen already shows, 1 to 1000 of them
-- OUTPUT:    [{id, cost, cost_base, total_cost}] for 'batch', [{id, price_buy}] for 'line', [{id, profit, final_profit}]
--            for 'bill', ordered by id. An id that is not this business's row is simply not in the answer (like a read
--            policy), so another business's ids give nothing away.
-- TABLES:    product_finish, reservation_order, reservation (read)
-- LOCKS:     none (a read)
-- CHECKS:    a staff login (fn_staff_login); 'batch': the owner, view_reports or receive_stock (the person receiving
--            stock types and corrects the supplier's cost); 'line' and 'bill': the owner or view_reports (NO_PERMISSION);
--            a known kind and 1 to 1000 ids (INVALID_VALUE)
-- CALLED BY: staff app: reports, the stock screen's batch costs
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and staff from the
--            login, never from inputs (RPC ONLY RULE). Writes nothing, so it has no Log row (P10 reads-only list).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, INVALID_VALUE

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
