-- product_img:
-- -id
-- -id_business
-- -id_product
-- -local_path
-- -cloud_path
-- -is_uploaded
-- -is_main
--
-- EXISTS ON:     both, synced
-- PURPOSE:       Up to 3 photos per product. The row syncs; the file itself is uploaded by its
--                own worker (IMAGE SYNC RULE). The path is built by the database, never sent by
--                the app (PHOTO PATH RULE).
-- USED BY:       menu page (add_product_image, mark_product_image_uploaded, delete_product_image:
--                'manage_menu'); the local upload worker; get_menu.
-- RELATIONSHIPS:
--   product(id_business, id) → product_img(id_business, id_product)   (one-to-many, max 3)
-- FIELDS:
--   id           (bigint) row number
--   id_business  (bigint) the business
--   id_product   (bigint) the product
--   local_path   (varchar(300)) the file on the local server's disk: products/{id_product}/{id}.webp;
--                NULL in cloud mode or when the file is lost
--   cloud_path   (varchar(300)) the storage object: {id_business}/products/{id_product}/{id}.webp,
--                built by add_product_image
--   is_uploaded  (boolean) true once the file exists at cloud_path
--   is_main      (boolean) the photo shown first
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_product_img_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_product_img_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
--   trg_product_img_cap  BEFORE INSERT → triggers/fn_product_img_cap.sql (max 3 per product, MAX_IMAGES)
-- FUNCTIONS:     rpc/add_product_image.sql, rpc/mark_product_image_uploaded.sql, rpc/delete_product_image.sql
-- RULES:
--   UNIQUE (id_business, id_product) WHERE is_main: at most one main photo per product.
--   CHECK cloud_path starts with this row's own business folder. Why: a path in another
--     business's folder would show (and on delete, remove) that business's photo (PHOTO PATH RULE).
--   May be hard-deleted any time; the file goes with it (SOFT-DELETE RULE).

-- DESIGN NOTES: moved word for word from the design notes on 2026-11-22. This is now the
-- only place they are written; the header above is the short summary of the same table.
-- Each line below starts with '--|'.
--| #max 3 images per product
--| product_img:   (DEFINED IN sql/tables/product_img.sql)
--| -id
--| -id_business
--| -id_product
--| -local_path   (varchar, nullable. File path on the local server disk: products/{id_product}/{id}.webp. NULL in cloud mode.)
--| -cloud_path   (varchar, NOT NULL. Object path in the cloud storage bucket: {id_business}/products/{id_product}/{id}.webp. Built by the database (add_product_image) from the login's business, the product and the new row's own id, never sent by the app, so it is never NULL and always inside this business's folder (PHOTO PATH RULE). It does NOT mean the file has been uploaded; use is_uploaded for that.)
--| -is_uploaded  (boolean, NOT NULL, default false. true once the file exists at cloud_path.)
--| -is_main
--|
--| PRIMARY KEY (id_business, id)
--|
--| CREATE UNIQUE INDEX uq_product_img_main ON product_img (id_business, id_product) WHERE is_main = true;
--|   -- at most ONE main image per product (a plain UNIQUE constraint cannot have a WHERE clause)
--|
--|
--|

CREATE TABLE public.product_img (
  id          bigserial    NOT NULL,
  id_business bigint       NOT NULL,
  id_product  bigint       NOT NULL,
  local_path  varchar(300) NULL,
  cloud_path  varchar(300) NOT NULL,
  is_uploaded boolean      NOT NULL DEFAULT false,
  is_main     boolean      NOT NULL DEFAULT false,
  CONSTRAINT product_img_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT product_img_product_fkey FOREIGN KEY (id_business, id_product)
    REFERENCES public.product (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT product_img_path_check
    CHECK (cloud_path = id_business::text || '/products/' || id_product::text || '/' || id::text || '.webp')
);

CREATE UNIQUE INDEX product_img_one_main_idx ON public.product_img (id_business, id_product) WHERE is_main;
