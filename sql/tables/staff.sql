-- staff:
-- -id
-- -id_business
-- -username
-- -password_hash
-- -is_admin
-- -is_active
-- -is_deleted
-- -theme_id
-- -color_mode
-- -created_at
--
-- EXISTS ON:     both, synced
-- PURPOSE:       The people who work in a business: the owner (one row, is_admin = true, created at
--                sign-up) and every staff member the owner adds. Login is organization_slug +
--                username + password (LOCAL LOGIN RULE; in cloud mode through Supabase Auth with
--                {username}@{organization_slug}.invalid, found by slug + username).
-- USED BY:       staff page (add_staff, update_staff: owner only), permissions page
--                (set_staff_permission), settings (set_my_theme, set_owner_pos_login), the local
--                server's login check, the cloud access token hook, fn_check_permission (every
--                staff action reads the caller's row, STAFF STILL ACTIVE RULE).
-- RELATIONSHIPS:
--   business(id) → staff(id_business)   (one-to-many)
--   staff(id_business, id) → access_permission(id_staff), and the id_staff / *_staff columns of
--     booking, reservation_discount, reservation_order, reservation_transaction, invoice_transaction,
--     expenditure, add_take_money, product_finish_movement, product_price, exchange_rate, the
--     history tables, reservation_order_pending.id_staff_approved, log, staff_push_subscription
--     (one-to-many)
-- FIELDS:
--   id             (bigint) row number
--   id_business    (bigint) the business
--   username       (varchar(50)) the login name; NULL only on the owner row until the owner sets
--                  a POS login
--   password_hash  (text) bcrypt hash, never plain text; no login can read this column
--                  (PASSWORD HASH RULE)
--   is_admin       (boolean) true only on the owner's row; set at sign-up, never changes
--   is_active      (boolean) false = suspended; refused from the next action on
--   is_deleted     (boolean) true = removed from the business; refused from the next action on
--   theme_id       (varchar(60)) the color theme this person chose; NULL or unknown = default
--   color_mode     (color_mode: system | light | dark)
--   created_at     (timestamptz)
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_staff_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_staff_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
--   trg_staff_admin_insert  BEFORE INSERT WHEN is_admin → triggers/fn_staff_admin_insert.sql
--   trg_staff_admin_update  BEFORE UPDATE WHEN owner row → triggers/fn_staff_admin_update.sql
-- FUNCTIONS:     rpc/add_staff.sql, rpc/update_staff.sql (owner only), rpc/set_my_theme.sql,
--                rpc/set_owner_pos_login.sql; fn_business_create_owner_staff (the owner row);
--                rpc/fn_check_permission.sql (reads it FOR SHARE on every staff action).
-- RULES:
--   UNIQUE (id_business, username) WHERE username IS NOT NULL. Why: login is slug + username.
--   CHECK username IS NOT NULL OR is_admin: only the owner may start without a username.
--   CHECK username and password_hash both set or both empty: a username needs a password.
--   CHECK NOT (is_active AND is_deleted): a removed person cannot be active.
--   OWNER ROW RULE: is_admin is set only by registration and never changes; the owner's row is
--     never suspended or removed (the two triggers, ADMIN_LOCKED).
--   Logins get SELECT on every column except password_hash (column grant, PASSWORD HASH RULE).
--     A column added later is added to that grant in the same migration.
--   Never hard-deleted (SOFT-DELETE RULE): old bills point to the staff member who took them.

CREATE TABLE public.staff (
  id            bigserial   NOT NULL,
  id_business   bigint      NOT NULL,
  username      varchar(50) NULL,
  password_hash text        NULL,
  is_admin      boolean     NOT NULL DEFAULT false,
  is_active     boolean     NOT NULL DEFAULT true,
  is_deleted    boolean     NOT NULL DEFAULT false,
  theme_id      varchar(60) NULL,
  color_mode    public.color_mode NOT NULL DEFAULT 'system',
  created_at    timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT staff_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT staff_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT staff_username_required_check CHECK (username IS NOT NULL OR is_admin),
  CONSTRAINT staff_login_pair_check CHECK ((username IS NULL) = (password_hash IS NULL)),
  CONSTRAINT staff_active_deleted_check CHECK (NOT (is_active AND is_deleted))
);

CREATE UNIQUE INDEX staff_username_key ON public.staff (id_business, username) WHERE username IS NOT NULL;
