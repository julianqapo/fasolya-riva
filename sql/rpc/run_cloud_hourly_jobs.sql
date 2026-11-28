-- run_cloud_hourly_jobs() — a PROCEDURE
--
-- RUNS ON:   cloud only
-- PURPOSE:   The cloud's hourly job for cloud-mode businesses (CUSTOMER ACCOUNT DELETION RULE step 2): for each deleted
--            customer who still has a finished delivery record at a business whose phone or address is not erased,
--            erase_customer_delivery_data on the cloud, one business at a time. (Hybrid businesses do the same on their
--            own local server, after list_deleted_customers.) Orders still in progress are erased by a later run.
-- INPUTS:    none
-- OUTPUT:    none
-- TABLES:    business_email_change (update: expires old requests), business, customer, customer_order_tracking (read),
--            push_outbox (insert: the paid-time reminders, fn_queue_paid_time_reminders; delete: rows sent or never
--            sendable more than 7 days ago, PUSH RULE), and those of erase_customer_delivery_data
-- LOCKS:     those of erase_customer_delivery_data, each in its own transaction
-- CHECKS:    only cloud-mode, open businesses; only finished orders
-- CALLED BY: pg_cron every hour, as the database owner (next to run_daily_jobs).
-- ACCESS:    a PROCEDURE with COMMIT between steps, not SECURITY DEFINER; never granted to logins.
-- ERRORS:    those of erase_customer_delivery_data.

CREATE PROCEDURE public.run_cloud_hourly_jobs()
LANGUAGE plpgsql
AS $$
DECLARE b record; c record;
BEGIN
  -- OWNER EMAIL CHANGE RULE: a request not confirmed within its hour shows 'expired' (confirm_email_change already
  -- refuses it after expires_at; this keeps the status true)
  UPDATE public.business_email_change SET status = 'expired', updated_at = pg_catalog.now()
   WHERE status = 'pending' AND expires_at <= pg_catalog.now();
  COMMIT;
  -- PUSH RULE: the owner's reminders 7, 3 and 1 days before the paid time ends (SUBSCRIPTION RULE point 5), and the queue
  -- kept short: a notification sent, or never sendable, more than 7 days ago is history nobody reads
  PERFORM public.fn_queue_paid_time_reminders();
  DELETE FROM public.push_outbox WHERE COALESCE(sent_at, created_at) < pg_catalog.now() - interval '7 days';
  COMMIT;
  -- CUSTOMER ACCOUNT DELETION RULE step 2, cloud mode: each cloud-mode business erases its own delivery records of
  -- deleted customers, one business at a time, each erase in its own transaction
  FOR b IN SELECT id FROM public.business WHERE sync_type = 'cloud' AND closed_at IS NULL ORDER BY id LOOP
    FOR c IN SELECT DISTINCT t.id_customer FROM public.customer_order_tracking t JOIN public.customer cu ON cu.id = t.id_customer AND cu.is_deleted
              WHERE t.id_business = b.id AND t.status IN ('delivered', 'picked_up', 'cancelled')
                AND (t.delivery_phone IS DISTINCT FROM '[erased]' OR t.delivery_address IS DISTINCT FROM '[erased]')
                AND (t.delivery_phone IS NOT NULL OR t.delivery_address IS NOT NULL)
     AND EXISTS (SELECT 1 FROM public.reservation r WHERE r.id_business = t.id_business AND r.id = t.id_reservation AND r.is_discharged) LOOP   -- bill closed (0102)
      PERFORM public.erase_customer_delivery_data(b.id, c.id_customer);
      COMMIT;
    END LOOP;
  END LOOP;
END
$$;
ALTER PROCEDURE public.run_cloud_hourly_jobs() OWNER TO CURRENT_USER;
REVOKE ALL ON PROCEDURE public.run_cloud_hourly_jobs() FROM PUBLIC;
