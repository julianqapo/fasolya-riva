-- 0082_deleted_customer_opens_new_account
--
-- RUNS ON: cloud
-- WHAT:    register_customer opens a deleted customer account again, empty, with created_at = now(). Every customer read of
--          its history shows only rows made since then: the read policies of join_table, reservation_order_pending,
--          customer_order_tracking, order_status and debt_confirmation, and list_my_orders, list_my_debts, answer_debt
--          (helpers fn_rls_customer_since, fn_rls_customer_order_current). ONE LOGIN TWO APPS RULE point 4.
-- WHY:     Since 0080 deleting a customer account keeps a login that owns a business, so the deleted account blocked that
--          login from the customer app for good. Example: Omar deletes his customer account in March and keeps running his
--          bakery; in April he opens the customer app to order at Riva's café and gets "this account was deleted". Now he
--          gets a new, empty account; his March orders, deliveries and debts are not shown (the two accounts are independent;
--          the businesses keep their own records).
-- MATCHES: sql/rpc/register_customer.sql, list_my_orders.sql, list_my_debts.sql, answer_debt.sql, fn_rls_customer_since.sql,
--          fn_rls_customer_order_current.sql; sql/RULES.md ONE LOGIN TWO APPS RULE, RLS SPEED RULE

-- rpc/fn_rls_customer_since.sql
CREATE FUNCTION public.fn_rls_customer_since()
RETURNS timestamptz
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT created_at FROM public.customer WHERE id = auth.uid() AND NOT is_deleted
$$;
ALTER FUNCTION public.fn_rls_customer_since() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_rls_customer_since() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_rls_customer_since() TO authenticated;

-- rpc/fn_rls_customer_order_current.sql
CREATE FUNCTION public.fn_rls_customer_order_current(p_id_business bigint, p_id_reservation bigint)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE((SELECT r.created_at >= public.fn_rls_customer_since() FROM public.reservation r
                    WHERE r.id_business = p_id_business AND r.id = p_id_reservation), false)
$$;
ALTER FUNCTION public.fn_rls_customer_order_current(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_rls_customer_order_current(bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_rls_customer_order_current(bigint, bigint) TO authenticated;

-- rpc/register_customer.sql
CREATE OR REPLACE FUNCTION public.register_customer(p_name text, p_nickname text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_uid();   -- not fn_customer_login: a deleted account may open a new one (0082)

  IF pg_catalog.char_length(COALESCE(p_nickname, '')) > 30 THEN PERFORM public.fn_raise('INVALID_VALUE', 'a nickname has at most 30 characters', NULL, NULL); END IF;
  INSERT INTO public.customer (id, email, name, nickname) VALUES (v_me, auth.jwt() ->> 'email', p_name, NULLIF(pg_catalog.btrim(p_nickname), ''))
  ON CONFLICT (id) DO UPDATE SET email = EXCLUDED.email, name = EXCLUDED.name, nickname = EXCLUDED.nickname, theme_id = NULL,
     color_mode = 'system', is_deleted = false, deleted_at = NULL, created_at = pg_catalog.now()
   WHERE public.customer.is_deleted;
  RETURN pg_catalog.jsonb_build_object('id', v_me);
END
$$;

-- rpc/list_my_orders.sql
CREATE OR REPLACE FUNCTION public.list_my_orders()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_login();

  RETURN pg_catalog.jsonb_build_object(
    'waiting', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_business', id_business, 'order_group', order_group, 'id', id,
       'id_product', id_product, 'quantity', quantity, 'status', status, 'rejected_reason', rejected_reason, 'is_gift_wish', is_gift_wish) ORDER BY id DESC)
       FROM public.reservation_order_pending WHERE id_customer = v_me AND created_at > pg_catalog.now() - interval '30 days'
         AND created_at >= public.fn_rls_customer_since()), '[]'::jsonb),   -- only this account's (0082)
    'tracking', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_business', t.id_business, 'id', t.id, 'order_type', t.order_type,
       'status', t.status) ORDER BY t.id DESC) FROM public.customer_order_tracking t
       JOIN public.reservation r ON r.id_business = t.id_business AND r.id = t.id_reservation
      WHERE t.id_customer = v_me AND r.created_at >= public.fn_rls_customer_since()), '[]'::jsonb));   -- only this account's (0082)
END
$$;

-- rpc/list_my_debts.sql
CREATE OR REPLACE FUNCTION public.list_my_debts()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid;
BEGIN
  v_me := public.fn_customer_login();
  RETURN COALESCE((
    SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', d.id, 'id_business', d.id_business, 'business_name', b.name,
             'id_reservation', t.id_reservation, 'amount', t.amount_in_base_currency,
             'still_owed', public.fn_bill_open_debt(t.id_business, t.id_reservation, t.id_business_customer),
             'currency', c.code, 'status', d.status, 'created_at', d.created_at, 'answered_at', d.answered_at)
             ORDER BY d.created_at DESC, d.id DESC)
      FROM public.debt_confirmation d
      JOIN public.reservation_transaction t ON t.id_business = d.id_business AND t.id = d.id_reservation_transaction
      JOIN public.business b ON b.id = d.id_business
      JOIN public.currency c ON c.id_business = d.id_business AND c.is_base
     WHERE d.id_customer = v_me AND d.created_at >= public.fn_rls_customer_since()), '[]'::jsonb);   -- only this account's (0082)
END
$$;

-- rpc/answer_debt.sql
CREATE OR REPLACE FUNCTION public.answer_debt(p_id_business bigint, p_id_debt_confirmation bigint, p_confirm boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_status text; v_new text;
BEGIN
  v_me := public.fn_customer_login();
  IF p_confirm IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'confirm or deny', 'debt_confirmation', p_id_debt_confirmation); END IF;
  SELECT status INTO v_status FROM public.debt_confirmation
   WHERE id_business = p_id_business AND id = p_id_debt_confirmation AND id_customer = v_me
     AND created_at >= public.fn_rls_customer_since() FOR UPDATE;   -- an old account's debt is not this account's (0082)
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'debt not found', 'debt_confirmation', p_id_debt_confirmation); END IF;
  v_new := CASE WHEN p_confirm THEN 'confirmed' ELSE 'denied' END;
  IF v_status = 'pending' THEN
    UPDATE public.debt_confirmation SET status = v_new, answered_at = pg_catalog.now()
     WHERE id_business = p_id_business AND id = p_id_debt_confirmation;
  ELSIF v_status <> v_new THEN
    PERFORM public.fn_raise('DEBT_ALREADY_ANSWERED', 'you already answered this debt', 'debt_confirmation', p_id_debt_confirmation);
  END IF;
  RETURN pg_catalog.jsonb_build_object('id', p_id_debt_confirmation, 'status', v_new);
END
$$;

-- the customer read policies: only the current account's rows (RLS SPEED RULE: the login and the start time read once per query)
ALTER POLICY join_table_self_read ON public.join_table
  USING (id_customer = (SELECT auth.uid()) AND created_at >= (SELECT public.fn_rls_customer_since()));
ALTER POLICY reservation_order_pending_self_read ON public.reservation_order_pending
  USING ((id_customer = (SELECT auth.uid()) AND created_at >= (SELECT public.fn_rls_customer_since()))
      OR (id_customer_gifter = (SELECT auth.uid()) AND updated_at >= (SELECT public.fn_rls_customer_since())));
ALTER POLICY customer_order_tracking_customer_read ON public.customer_order_tracking
  USING (id_customer = (SELECT auth.uid()) AND public.fn_rls_customer_order_current(id_business, id_reservation));
ALTER POLICY order_status_customer_read ON public.order_status USING (EXISTS (SELECT 1 FROM public.customer_order_tracking t
  WHERE t.id_business = order_status.id_business AND t.id = order_status.id_customer_order_tracking AND t.id_customer = (SELECT auth.uid())
    AND public.fn_rls_customer_order_current(t.id_business, t.id_reservation)));
ALTER POLICY debt_confirmation_self_read ON public.debt_confirmation
  USING (id_customer = (SELECT auth.uid()) AND created_at >= (SELECT public.fn_rls_customer_since()));
