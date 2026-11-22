-- 0037_realtime_publication
--
-- RUNS ON: cloud
-- WHAT:    Adds the tables whose changes appear live on screen to Supabase's publication supabase_realtime (REALTIME
--          RULE). Creates the publication first where it does not exist (a plain Postgres test database).
-- WHY:     the design relies on live changes (the local server watches reservation_order_pending; chat messages arrive
--          live; staff screens follow bills and order steps), but the publication was empty on the dev project, so no
--          change was ever sent. Example: a customer orders from the app and the online-orders screen stays empty until
--          someone reloads it. Who receives a change is decided by each table's RLS (Supabase checks it per subscriber).
-- MATCHES: sql/RULES.md REALTIME RULE

DO $$
DECLARE t text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_publication WHERE pubname = 'supabase_realtime') THEN
    CREATE PUBLICATION supabase_realtime;
  END IF;
  FOREACH t IN ARRAY ARRAY['reservation', 'reservation_order', 'reservation_transaction', 'place', 'booking',
                           'customer_order_tracking', 'order_status', 'reservation_order_pending', 'join_table',
                           'customer_chat', 'customer_chat_message', 'customer_block'] LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_publication_tables WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = t) THEN
      EXECUTE pg_catalog.format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', t);
    END IF;
  END LOOP;
END $$;
