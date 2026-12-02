-- 0200_staff_language_readable
--
-- RUNS ON: both
-- WHAT:    Logins may read staff.language (added in 0198), like every other staff column but password_hash.
-- WHY:     Logins read the staff table through a column grant (PASSWORD HASH RULE, sql/tables/staff.sql: "A column added
--          later is added to that grant in the same migration"); 0198 missed it, so the staff app could not read the
--          language back at sign-in. Example: Hevi picks Kurdish; at her next sign-in the app could not read it and kept
--          the tablet's Arabic. Its own migration because 0198 had already run on the development databases.
-- SAFE:    A read grant only; nothing is written. password_hash stays unreadable.
-- MATCHES: sql/tables/staff.sql (RULES: the column grant)

GRANT SELECT (language) ON public.staff TO authenticated;
