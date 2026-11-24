-- 0077_rls_reads_login_once
--
-- RUNS ON: cloud
-- WHAT:    The 13 read policies that called auth.uid() or auth.jwt() bare now write (SELECT auth.uid()) /
--          (SELECT auth.jwt()), so Postgres reads the login once per query instead of once per row (RLS SPEED RULE).
--          Same rows are visible as before; only the speed changes.
-- WHY:     Supabase's advisor (auth_rls_initplan, dev project 2026-11-23). Example: a customer's "my orders" screen
--          called auth.uid() for every waiting-order row of every business, so it slowed down as the app grew.
-- MATCHES: sql/RULES.md RLS SPEED RULE (the policies of 0022 and 0066)

ALTER POLICY customer_self_read ON public.customer USING (id = (SELECT auth.uid()));
ALTER POLICY customer_contact_self_read ON public.customer_contact USING (id_customer = (SELECT auth.uid()));
ALTER POLICY customer_location_self_read ON public.customer_location USING (id_customer = (SELECT auth.uid()));
ALTER POLICY join_table_self_read ON public.join_table USING (id_customer = (SELECT auth.uid()));
ALTER POLICY reservation_order_pending_self_read ON public.reservation_order_pending USING (id_customer = (SELECT auth.uid()) OR id_customer_gifter = (SELECT auth.uid()));
ALTER POLICY customer_chat_participant_read ON public.customer_chat USING ((SELECT auth.uid()) IN (id_customer_requester, id_customer_receiver));
ALTER POLICY customer_chat_message_participant_read ON public.customer_chat_message USING (EXISTS (SELECT 1 FROM public.customer_chat c WHERE c.id_business = customer_chat_message.id_business
    AND c.id = customer_chat_message.id_customer_chat AND (SELECT auth.uid()) IN (c.id_customer_requester, c.id_customer_receiver)));
ALTER POLICY customer_block_self_read ON public.customer_block USING (id_customer_blocker = (SELECT auth.uid()));
ALTER POLICY customer_push_subscription_self_read ON public.customer_push_subscription USING (id_customer = (SELECT auth.uid()));
ALTER POLICY customer_order_tracking_customer_read ON public.customer_order_tracking USING (id_customer = (SELECT auth.uid()));
ALTER POLICY order_status_customer_read ON public.order_status USING (EXISTS (SELECT 1 FROM public.customer_order_tracking t WHERE t.id_business = order_status.id_business
    AND t.id = order_status.id_customer_order_tracking AND t.id_customer = (SELECT auth.uid())));
ALTER POLICY staff_push_subscription_self_read ON public.staff_push_subscription USING (id_business = (SELECT public.fn_rls_staff_business()) AND id_staff = NULLIF((SELECT auth.jwt()) ->> 'id_staff', '')::bigint);
ALTER POLICY debt_confirmation_self_read ON public.debt_confirmation USING (id_customer = (SELECT auth.uid()));
