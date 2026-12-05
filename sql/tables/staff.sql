-- staff:
-- -id
-- -id_business
-- -username
-- -password_hash
-- -is_admin
-- -is_active
-- -is_deleted
-- -color_mode
-- -language
-- -created_at
-- -login_valid_from
--
-- EXISTS ON:     both, synced
-- PURPOSE:       The people who work in a business: the owner (one row, is_admin = true, created at
--                sign-up) and every staff member the owner adds. Login is organization_slug +
--                username + password, always checked by the server, in both modes; staff have no
--                Supabase Auth account (LOCAL LOGIN RULE).
-- USED BY:       staff page (add_staff, update_staff: owner only), permissions page
--                (set_staff_permission), settings (set_owner_pos_login), the look on every page
--                (set_my_theme; read at login), the local server's login check, the cloud access token hook, fn_staff_login (every
--                staff action reads the caller's row, STAFF STILL ACTIVE RULE).
-- RELATIONSHIPS:
--   business(id) → staff(id_business)   (one-to-many)
--   staff(id_business, id) → access_permission(id_staff), and the id_staff / *_staff columns of
--     booking, reservation_discount, reservation_order, reservation_transaction, invoice_transaction,
--     expenditure, add_take_money, product_finish_movement, product_price, exchange_rate, the
--     history tables, reservation_order_pending.id_staff_approved, log, staff_push_subscription
--     (one-to-many)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id             (bigint) row number
--   id_business    (bigint) the business
--   -username (nullable only for the owner row until he sets one. Login is organization_slug + username. Required for every other staff.)
--     Type: varchar(50).
--   -password_hash (nullable only when username is NULL. bcrypt. NEVER plaintext. NEVER readable by a login (PASSWORD HASH RULE). Used for POS login: check_staff_password compares the password with it, in both modes (LOCAL LOGIN RULE, LOGIN TRY LIMIT RULE). Only a strong password is ever hashed (STAFF PASSWORD RULE).)
--     Why keep password_hash in cloud mode: if the business later switches to hybrid,
--     the local server checks logins against password_hash (LOCAL LOGIN RULE). If it
--     were only in Supabase Auth, nobody could log in after the switch.
--   -is_admin (to give the admin previladge permission. true only on the owner's row, set by the registration trigger; never changes afterwards: OWNER ROW RULE below)
--     Type: boolean.
--   -is_active   (false = suspended. Takes effect on the staff member's very next action, even on a
--                 phone that is still logged in: STAFF STILL ACTIVE RULE.)
--     Type: boolean.
--   -is_deleted  (true = removed from the business. Same: refused from the next action on.)
--     Type: boolean.
--   -color_mode (ENUM: 'system', 'light', 'dark', NOT NULL, default 'system'. The look this staff member chose:
--                'light' = the app's light theme, 'dark' = its dark theme, 'system' = "Automatic", which follows
--                the device. The one column for it (owner, 2026-12-01: theme_id removed in 0196, since there are only
--                these three choices and two columns could disagree, e.g. theme_id 'dark' with color_mode 'light').)
--     Why on the Staff row: staff share tablets; when someone logs in, the tablet switches to
--     their theme, and the choice follows them to any device. It syncs like the rest of Staff.
--   -language   (varchar(3), nullable; 0198. The app language this staff member chose: 'en', 'ar', 'syr' or 'ku'. NULL = never
--                chosen: the device keeps its own. Saved when they pick a language, applied when they sign in.
--                Why (owner, 2026-12-01): staff share tablets, so the language follows the person like the look.
--                Example: Ahmad leaves the bar tablet in Arabic; Hevi signs in and gets her Kurdish.)
--   created_at     (timestamptz)
--   -login_valid_from (timestamptz, nullable. Set by update_staff to fn_login_time() (now(); on the
--                shop PC its time corrected by the cloud's, the one its logins carry) when the password or username changes, or
--                the member is suspended or removed. A POS token issued before it is refused (LOGIN_AGAIN) and
--                reads nothing, so every device still logged in as this person logs in again (STAFF TOKEN RULE).
--                NULL = never changed since the row was made. The owner's email login is not affected.)
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_staff_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_staff_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
--   trg_staff_admin_insert  BEFORE INSERT WHEN is_admin → triggers/fn_staff_admin_insert.sql
--   trg_staff_admin_update  BEFORE UPDATE WHEN owner row → triggers/fn_staff_admin_update.sql
-- FUNCTIONS:     rpc/add_staff.sql, rpc/update_staff.sql (owner only), rpc/set_my_theme.sql, rpc/set_my_language.sql,
--                rpc/set_owner_pos_login.sql; fn_business_create_owner_staff (the owner row);
--                rpc/fn_staff_login.sql (reads it FOR SHARE on every staff action).
-- RULES:
--   Usernames are saved in lowercase by add_staff and update_staff, so the unique index already ignores capitals;
--     both also compare ignoring capitals (LOOK-ALIKE NAME RULE, 0057).
--   OWNER ROW RULE: is_admin is set only by registration and never changes; the owner's row is
--     never suspended or removed (the two triggers, ADMIN_LOCKED).
--   Logins get SELECT on every column except password_hash (column grant, PASSWORD HASH RULE).
--     A column added later is added to that grant in the same migration.
--   Never hard-deleted (SOFT-DELETE RULE): old bills point to the staff member who took them.
--   PRIMARY KEY (id_business, id)
--   UNIQUE (id_business, username) WHERE username IS NOT NULL
--   UNIQUE (id_business) WHERE is_admin (0075, OWNER ROW RULE): one owner per business, held by the table too, because
--     the owner triggers skip during a sync push. Why: with two owner rows the owner's login picks one at random.
--   -
--   CHECK (
--     username IS NOT NULL
--     OR is_admin = true
--   )
--     every staff member has a username; only the owner row may start without one
--
--   CHECK (
--     (username IS NULL AND password_hash IS NULL)
--     OR
--     (username IS NOT NULL AND password_hash IS NOT NULL)
--   )
--     username login requires local password hash
--
--   CHECK (
--     NOT (is_active = true AND is_deleted = true)
--   )
--     a staff row cannot be active AND soft-deleted at the same time.
--     is_deleted = true means "removed from the business": is_active must be false.
--     is_active = false with is_deleted = false means "suspended but still on record".
--
--   No cross-business email trigger: Staff has no email (login is organization_slug + username,
--   unique per business), so a person working at two businesses is two separate Staff rows.
--   Why written here: an older version had a trigger comparing Staff.email; that column was
--   removed, and leaving the trigger would make Postgres reject it ("column email does not
--   exist") and block every Staff insert, including the owner row created at registration.

CREATE TABLE public.staff (
  id            bigserial   NOT NULL,
  id_business   bigint      NOT NULL,
  username      varchar(50) NULL,
  password_hash text        NULL,
  is_admin      boolean     NOT NULL DEFAULT false,
  is_active     boolean     NOT NULL DEFAULT true,
  is_deleted    boolean     NOT NULL DEFAULT false,
  color_mode    public.color_mode NOT NULL DEFAULT 'system',
  created_at    timestamptz NOT NULL DEFAULT pg_catalog.now(),
  login_valid_from timestamptz NULL,
  language      varchar(3)  NULL,   -- 0198: the app language this person chose; NULL = the device's
  CONSTRAINT staff_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT staff_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT staff_username_required_check CHECK (username IS NOT NULL OR is_admin),
  CONSTRAINT staff_login_pair_check CHECK ((username IS NULL) = (password_hash IS NULL)),
  CONSTRAINT staff_active_deleted_check CHECK (NOT (is_active AND is_deleted)),
  -- DATABASE IS THE GATE RULE (0068): usernames are saved in lowercase, so the unique index ignores capitals (LOOK-ALIKE NAME RULE)
  CONSTRAINT staff_username_lower_check CHECK (username = pg_catalog.lower(username)),
  -- 0198: one of the app's four languages, or none chosen
  CONSTRAINT staff_language_check CHECK (language IN ('en', 'ar', 'syr', 'ku'))
);

CREATE UNIQUE INDEX staff_username_key ON public.staff (id_business, username) WHERE username IS NOT NULL;
CREATE UNIQUE INDEX staff_one_owner_idx ON public.staff (id_business) WHERE is_admin;
