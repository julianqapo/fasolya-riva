-- 0224_product_photos_public
--
-- RUNS ON: cloud
-- WHAT:    Makes the storage bucket 'products' (the dish photos) public to read: every photo has a plain address that never
--          ends (<project>/storage/v1/object/public/products/<cloud_path>), and the apps show it with no signed link.
--          Writing stays exactly as it was: only into the login's own business folder, by the owner or staff with
--          manage_menu (products_write_own_folder, products_update_own_folder, products_delete_own_folder, 0041). The read
--          policies stay (products_read, products_read_menu), so an app still on the version before, which asks for signed
--          links, keeps working. Runs only where Supabase Storage exists.
-- WHY:     Dish photos are made to be seen (owner, 2026-12-05: "images should be publicly available for anyone"). A signed
--          link ends after an hour and must be asked for first, photo by photo; the shop PC's own links died with every
--          restart of its program. Example: the owner taps Update now at 8 pm; the dishes a waiter scrolls to afterwards
--          showed no photo until the page was opened again. A public address is never refused, and browsers keep the file.
-- ACCEPTED: anyone who guesses an address (business/products/dish/photo, all numbers) sees that photo, also of a dish removed
--          or not on the menu yet, or of a closed business (owner, 2026-12-05). Nothing else is in this bucket.
-- MATCHES: sql/RULES.md IMAGE SYNC RULE (the bucket); shared/services/supabase/menu.ts, customer.ts; shop-pc/server/src/server.ts
DO $$
BEGIN
  IF pg_catalog.to_regclass('storage.buckets') IS NOT NULL THEN
    UPDATE storage.buckets SET public = true WHERE id = 'products';
  END IF;
END $$;
