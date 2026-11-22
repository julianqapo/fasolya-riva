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
--                server's login check, the cloud access token hook, fn_staff_login (every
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
--                rpc/fn_staff_login.sql (reads it FOR SHARE on every staff action).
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

-- DESIGN NOTES: moved word for word from the design notes on 2026-11-22. This is now the
-- only place they are written; the header above is the short summary of the same table.
-- Each line below starts with '--|'.
--| Staff:   (DEFINED IN sql/tables/staff.sql)
--| -id
--| -id_business
--| -username (nullable only for the owner row until he sets one. Login is organization_slug + username. Required for every other staff.)
--| -password_hash (nullable only when username is NULL. bcrypt. NEVER plaintext. NEVER readable by a login (PASSWORD HASH RULE). Used for POS login. In cloud mode the app signs the staff member in through Supabase Auth with a generated address {username}@{organization_slug}.invalid, which is never shown to staff. In cloud mode, whenever a password is set or changed, password_hash is updated in the same step as the Supabase Auth password.)
--|   -- Why keep password_hash in cloud mode: if the business later switches to hybrid,
--|   -- the local server checks logins against password_hash (LOCAL LOGIN RULE). If it
--|   -- were only in Supabase Auth, nobody could log in after the switch.
--| -is_admin (to give the admin previladge permission. true only on the owner's row, set by the registration trigger; never changes afterwards: OWNER ROW RULE below)
--| -is_active   (false = suspended. Takes effect on the staff member's very next action, even on a
--|               phone that is still logged in: STAFF STILL ACTIVE RULE.)
--| -is_deleted  (true = removed from the business. Same: refused from the next action on.)
--| -theme_id   (varchar(60), nullable. The color theme this staff member chose, e.g.
--|              'sapphire-champagne' (a file id in shared/ui/themes/). NULL or an id that no
--|              longer exists = the default theme.)
--| -color_mode (ENUM: 'system', 'light', 'dark', NOT NULL, default 'system'. 'system' follows
--|              the device's own light/dark setting.)
--|   -- Why on the Staff row: staff share tablets; when someone logs in, the tablet switches to
--|   -- their theme, and the choice follows them to any device. It syncs like the rest of Staff.
--| -created_at
--|
--| PRIMARY KEY (id_business, id)
--| UNIQUE (id_business, username) WHERE username IS NOT NULL
--| -
--| CHECK (
--|   username IS NOT NULL
--|   OR is_admin = true
--| )
--|   -- every staff member has a username; only the owner row may start without one
--|
--|
--| CHECK (
--|   (username IS NULL AND password_hash IS NULL)
--|   OR
--|   (username IS NOT NULL AND password_hash IS NOT NULL)
--| )
--|   -- username login requires local password hash
--|
--| CHECK (
--|   NOT (is_active = true AND is_deleted = true)
--| )
--|   -- a staff row cannot be active AND soft-deleted at the same time.
--|   -- is_deleted = true means "removed from the business": is_active must be false.
--|   -- is_active = false with is_deleted = false means "suspended but still on record".
--|
--|
--|
--| -- No cross-business email trigger: Staff has no email (login is organization_slug + username,
--| -- unique per business), so a person working at two businesses is two separate Staff rows.
--| -- Why written here: an older version had a trigger comparing Staff.email; that column was
--| -- removed, and leaving the trigger would make Postgres reject it ("column email does not
--| -- exist") and block every Staff insert, including the owner row created at registration.
--|
--|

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
