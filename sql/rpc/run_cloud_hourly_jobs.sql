-- run_cloud_hourly_jobs() — a PROCEDURE
--
-- RUNS ON:   cloud only
-- PURPOSE:   The cloud's hourly job for cloud-mode businesses (CUSTOMER ACCOUNT DELETION RULE step 2): for each deleted
--            customer who still has a finished delivery record at a business whose phone or address is not erased,
--            erase_customer_delivery_data on the cloud, one business at a time. (Hybrid businesses do the same on their
--            own local server, after list_deleted_customers.) Orders still in progress are erased by a later run.
-- INPUTS:    none
-- OUTPUT:    none
-- TABLES:    business, customer, customer_order_tracking (read), and those of erase_customer_delivery_data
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
  -- CUSTOMER ACCOUNT DELETION RULE step 2, cloud mode: each cloud-mode business erases its own delivery records of
  -- deleted customers, one business at a time, each erase in its own transaction
  FOR b IN SELECT id FROM public.business WHERE sync_type = 'cloud' AND closed_at IS NULL ORDER BY id LOOP
    FOR c IN SELECT DISTINCT t.id_customer FROM public.customer_order_tracking t JOIN public.customer cu ON cu.id = t.id_customer AND cu.is_deleted
              WHERE t.id_business = b.id AND t.status IN ('delivered', 'picked_up', 'cancelled')
                AND (t.delivery_phone IS DISTINCT FROM '[erased]' OR t.delivery_address IS DISTINCT FROM '[erased]')
                AND (t.delivery_phone IS NOT NULL OR t.delivery_address IS NOT NULL) LOOP
      PERFORM public.erase_customer_delivery_data(b.id, c.id_customer);
      COMMIT;
    END LOOP;
  END LOOP;
END
$$;
ALTER PROCEDURE public.run_cloud_hourly_jobs() OWNER TO CURRENT_USER;
REVOKE ALL ON PROCEDURE public.run_cloud_hourly_jobs() FROM PUBLIC;
