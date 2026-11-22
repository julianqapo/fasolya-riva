-- 0022_cloud_read_policies
--
-- RUNS ON: cloud
-- WHAT:    The read policies (RLS) of the cloud: customers read only their own rows (account, phones, addresses,
--          joins, waiting orders, chats they are in, blocks, push rows, their delivery orders and steps); staff
--          read the customers who joined or ordered at their business, its joins and waiting orders; the
--          business's active local server reads what it must (joins and waiting orders for approval and the
--          debt check; bills, lines, sections, printers, places, products, staff for printing in cloud mode).
-- WHY:     BUSINESS ISOLATION and the CUSTOMER CHAT RULE: no business reads chats, staff never read saved phones
--          or addresses, and customers never read business tables directly (they use get_menu / get_my_bill, so
--          costs and profit are never sent to a phone). No write policy anywhere (RPC ONLY RULE).
-- MATCHES: sql/rpc/fn_rls_server_business.sql; the RLS lines of the sql/tables/ files.

-- rpc/fn_rls_server_business.sql
CREATE FUNCTION public.fn_rls_server_business()
RETURNS bigint
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT s.id_business FROM public.business_sync s
   WHERE COALESCE(auth.jwt() ->> 'login_kind', '') IN ('sync', 'server')
     AND s.id_business = NULLIF(auth.jwt() ->> 'id_business', '')::bigint
     AND s.id_local_server IS NOT NULL AND s.id_local_server::text = COALESCE(auth.jwt() ->> 'id_local_server', '')
$$;
ALTER FUNCTION public.fn_rls_server_business() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_rls_server_business() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_rls_server_business() TO authenticated;

-- customers: their own rows only
CREATE POLICY customer_self_read ON public.customer FOR SELECT TO authenticated USING (id = auth.uid());
CREATE POLICY customer_contact_self_read ON public.customer_contact FOR SELECT TO authenticated USING (id_customer = auth.uid());
CREATE POLICY customer_location_self_read ON public.customer_location FOR SELECT TO authenticated USING (id_customer = auth.uid());
CREATE POLICY join_table_self_read ON public.join_table FOR SELECT TO authenticated USING (id_customer = auth.uid());
CREATE POLICY reservation_order_pending_self_read ON public.reservation_order_pending FOR SELECT TO authenticated
  USING (id_customer = auth.uid() OR id_customer_gifter = auth.uid());
CREATE POLICY customer_chat_participant_read ON public.customer_chat FOR SELECT TO authenticated
  USING (auth.uid() IN (id_customer_requester, id_customer_receiver));
CREATE POLICY customer_chat_message_participant_read ON public.customer_chat_message FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.customer_chat c WHERE c.id_business = customer_chat_message.id_business
                   AND c.id = customer_chat_message.id_customer_chat AND auth.uid() IN (c.id_customer_requester, c.id_customer_receiver)));
CREATE POLICY customer_block_self_read ON public.customer_block FOR SELECT TO authenticated USING (id_customer_blocker = auth.uid());
CREATE POLICY customer_push_subscription_self_read ON public.customer_push_subscription FOR SELECT TO authenticated USING (id_customer = auth.uid());
CREATE POLICY customer_order_tracking_customer_read ON public.customer_order_tracking FOR SELECT TO authenticated USING (id_customer = auth.uid());
CREATE POLICY order_status_customer_read ON public.order_status FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.customer_order_tracking t WHERE t.id_business = order_status.id_business
                   AND t.id = order_status.id_customer_order_tracking AND t.id_customer = auth.uid()));

-- staff: customers who joined or ordered at their business (never a deleted one); joins and waiting orders of
-- their business (a gift wish only once someone gifted it); their own push rows. Never chats, blocks, phones or addresses.
CREATE POLICY customer_staff_read ON public.customer FOR SELECT TO authenticated
  USING (NOT is_deleted AND (
    EXISTS (SELECT 1 FROM public.join_table j WHERE j.id_business = (SELECT public.fn_rls_staff_business()) AND j.id_customer = customer.id)
    OR EXISTS (SELECT 1 FROM public.reservation_order_pending p WHERE p.id_business = (SELECT public.fn_rls_staff_business()) AND p.id_customer = customer.id)));
CREATE POLICY join_table_staff_read ON public.join_table FOR SELECT TO authenticated USING (id_business = (SELECT public.fn_rls_staff_business()));
CREATE POLICY reservation_order_pending_staff_read ON public.reservation_order_pending FOR SELECT TO authenticated
  USING (id_business = (SELECT public.fn_rls_staff_business()) AND (NOT is_gift_wish OR id_customer_gifter IS NOT NULL));
CREATE POLICY staff_push_subscription_self_read ON public.staff_push_subscription FOR SELECT TO authenticated
  USING (id_business = (SELECT public.fn_rls_staff_business()) AND id_staff = NULLIF(auth.jwt() ->> 'id_staff', '')::bigint);

-- the business's active local server (sync account or printer server): what it must read on the cloud
CREATE POLICY join_table_server_read ON public.join_table FOR SELECT TO authenticated USING (id_business = (SELECT public.fn_rls_server_business()));
CREATE POLICY reservation_order_pending_server_read ON public.reservation_order_pending FOR SELECT TO authenticated
  USING (id_business = (SELECT public.fn_rls_server_business()));
CREATE POLICY business_server_read ON public.business FOR SELECT TO authenticated USING (id = (SELECT public.fn_rls_server_business()));
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['reservation', 'reservation_order', 'menu', 'menu_printer', 'place', 'product', 'staff'] LOOP
    EXECUTE pg_catalog.format('CREATE POLICY %1$s_server_read ON public.%1$I FOR SELECT TO authenticated
      USING (id_business = (SELECT public.fn_rls_server_business()))', t);
  END LOOP;
END $$;
