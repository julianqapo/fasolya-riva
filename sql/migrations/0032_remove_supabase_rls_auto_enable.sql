-- 0032_remove_supabase_rls_auto_enable
--
-- RUNS ON: cloud
-- WHAT:    Removes the event trigger ensure_rls and its function public.rls_auto_enable, if they exist.
-- WHY:     Supabase adds them to a new project ("enable RLS automatically"); they are not ours, so the live cloud
--          differed from sql/ (SQL FIRST RULE), and the permission matrix test found an unknown function. They are not
--          needed: every migration turns on RLS for each table it creates. Not a removal of our schema (Database rules 1):
--          nothing in sql/ ever created them. IF EXISTS: a database built without that option has neither.
-- MATCHES: nothing in sql/ (the objects are removed, not described)

DROP EVENT TRIGGER IF EXISTS ensure_rls;
DROP FUNCTION IF EXISTS public.rls_auto_enable();
