-- 0188_releases_bucket
--
-- RUNS ON: cloud
-- WHAT:    Creates the storage bucket 'releases', public to read: releases.json, its signature releases.json.sig and every
--          shop PC update package (fasolya-shop-pc-<version>-<platform>.tar.gz). No storage policy lets a login write
--          it: only the release workflow, with the project's own service key, uploads to it. Runs only where Supabase
--          Storage exists.
-- WHY:     Every shop PC checks for a new version every hour and downloads it from here (CLAUDE.md section 2, Releases and
--          updates), even a PC not paired yet, so reading needs no login; what it reads is signed with Fasolya's release
--          key, so a file changed in the bucket is refused by every PC. Example: release 1.9 is published; at 4 am every
--          shop PC on 1.8 has downloaded, checked and installed it.
-- MATCHES: sql/RULES.md SCHEMA DEPLOYMENT RULE (the shop PC's updates); shop-pc/server/src/updates.ts
DO $$
BEGIN
  IF pg_catalog.to_regclass('storage.buckets') IS NOT NULL THEN
    INSERT INTO storage.buckets (id, name, public) VALUES ('releases', 'releases', true)
    ON CONFLICT (id) DO UPDATE SET public = true;
  END IF;
END $$;
