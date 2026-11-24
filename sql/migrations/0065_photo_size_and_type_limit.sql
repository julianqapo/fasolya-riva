-- 0065_photo_size_and_type_limit
--
-- RUNS ON: cloud
-- WHAT:    The storage bucket 'products' accepts only WebP images (image/webp) of at most 1 MB. Storage refuses anything
--          else before it is saved.
-- WHY:     PHOTO PATH RULE: the app shrinks every photo to WebP, about 300 KB, and the database builds every photo path
--          with .webp; 0041 created the bucket without limits, so any staff member with manage_menu could upload any
--          file of any size (Supabase's default: 50 MB). Example: ten 50 MB videos saved as "burger photos" are
--          downloaded by every customer who opens the menu on mobile data, and the storage bill grows; or an .html or
--          .svg file with a script in it is served from the photo address. 1 MB leaves plenty of room over 300 KB.
-- MATCHES: sql/RULES.md PHOTO PATH RULE (the bucket's limits)

DO $$
BEGIN
  IF pg_catalog.to_regclass('storage.buckets') IS NOT NULL THEN
    UPDATE storage.buckets SET file_size_limit = 1048576, allowed_mime_types = ARRAY['image/webp'] WHERE id = 'products';
  END IF;
END $$;
