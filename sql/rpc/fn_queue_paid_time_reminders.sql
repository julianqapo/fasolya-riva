-- fn_queue_paid_time_reminders() RETURNS integer
--
-- RUNS ON:   cloud only
-- PURPOSE:   SUBSCRIPTION RULE point 5 and PUSH RULE: queues the owner's reminder 7, 3 and 1 days before a business's paid
--            time ends (business.subscribed_until), once each (push_outbox, audience 'owner', ref '<end date>/<days>').
--            Days are counted up: 6 days and 2 hours left is "7 days". Closed businesses and those whose time already
--            ended get none. A new payment moves the end date, so the next reminders are new rows.
-- INPUTS:    none
-- OUTPUT:    how many reminders were queued
-- TABLES:    business (read), push_outbox (insert)
-- LOCKS:     none (UNIQUE (id_business, event, ref, audience): the hourly run queues each reminder once)
-- CHECKS:    none
-- CALLED BY: run_cloud_hourly_jobs
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    none

CREATE FUNCTION public.fn_queue_paid_time_reminders()
RETURNS integer
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v_count integer;
BEGIN
  INSERT INTO public.push_outbox (id_business, event, ref, audience)
  SELECT b.id, 'paid_time_ends', pg_catalog.to_char(b.subscribed_until AT TIME ZONE 'UTC', 'YYYY-MM-DD') || '/' || d.days, 'owner'
    FROM public.business b
    CROSS JOIN LATERAL (SELECT pg_catalog.ceil(EXTRACT(EPOCH FROM b.subscribed_until - pg_catalog.now()) / 86400)::integer AS days) d
   WHERE b.closed_at IS NULL AND b.subscribed_until > pg_catalog.now() AND d.days IN (7, 3, 1)
  ON CONFLICT (id_business, event, ref, audience) DO NOTHING;
  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count;
END
$$;
ALTER FUNCTION public.fn_queue_paid_time_reminders() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_queue_paid_time_reminders() FROM PUBLIC;
