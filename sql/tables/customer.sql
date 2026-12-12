-- customer:
-- -id
-- -email
-- -name
-- -nickname
-- -color_mode
-- -language
-- -photo_choice
-- -photo_path
-- -enable_chat
-- -is_deleted
-- -deleted_at
-- -created_at
--
-- EXISTS ON:     cloud only
-- PURPOSE:       A customer's app account, shared by every business (one login for all of them).
--                Its id is the customer's Supabase login id. Deleting the account erases the
--                personal data and keeps the row, because old bills point to its id
--                (CUSTOMER ACCOUNT DELETION RULE).
-- USED BY:       the customer app (register_customer, update_my_profile, delete_customer_account);
--                staff see customers who joined or ordered at their business (RLS), by nickname only
--                (CUSTOMER NAME READ RULE), and so does the business's shop PC in hybrid (0157);
--                rpc/get_my_profile.sql (the customer's own name and email).
-- RELATIONSHIPS:
--   customer(id) → customer_contact(id_customer), customer_location(id_customer),
--     customer_push_subscription(id_customer)   (one-to-many, with foreign keys: all cloud only)
--   customer(id) → the uuid id_customer columns of tables on both servers, WITHOUT foreign keys
--     (CUSTOMER ID RULE)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   -id (uuid. The customer's Supabase login id: the same value as auth.uid() for this
--        customer. Set by the registration flow from the new auth account; never generated
--        separately. NO FOREIGN KEY to auth.users (closed decision): when a customer deletes
--        their account, the login is deleted but the cleared Customer row stays, because old
--        bills point to its id (CUSTOMER ACCOUNT DELETION RULE). A foreign key would either block
--        deleting the login or delete the row old bills point to.)
--     Why the login id and not a separate number: the access rules must tell which customer
--     row belongs to the person logged in. With Customer.id = auth.uid(), "your own row" is
--     simply id = auth.uid(). With a separate bigint id, `id = auth.uid()` compares a number
--     with a uuid, Postgres refuses to create the rule, and nothing would link a login to
--     its customer row, so customers would see none of their orders, phones or addresses.
--   email       (varchar(320)) NULL after the account is deleted
--   name        (varchar(200)) NULL only after the account is deleted. The real name, private: staff see it only for a
--               debt the customer confirmed (DEBT CONFIRMED FIRST RULE). Asked at sign-up, with email or Face ID (0291).
--   -nickname (varchar(30), NULL only after the account is deleted. The name other customers see on gift wishes and in
--              chat, instead of the real name. Asked with the name at sign-up, with email or Face ID (0291, owner 2026-12-12).)
--     Why: customers who do not know each other must stay anonymous. The real name, email,
--     phone and address are never shown to other customers; only the nickname and the
--     table number.
--   -color_mode (ENUM: 'system', 'light', 'dark', NOT NULL, default 'system'. The look this customer chose:
--                'light', 'dark', or 'system' = "Automatic", following the device. The one column for it (owner,
--                2026-12-01: theme_id removed in 0197, as on Staff).)
--     Why on the account: the choice follows the customer to any phone (same rule as Staff).
--   -language   (varchar(3), nullable; 0199. The app language this customer chose: 'en', 'ar', 'syr' or 'ku'. NULL = never
--                chosen: the device keeps its own. Saved when they pick a language, applied when they sign in.
--                Why (owner, 2026-12-01): the choice follows the customer to any phone, like the look. Example: Lana
--                reads Kurdish; she signs in on her new phone and the app opens in Kurdish.)
--   -enable_chat (boolean, NOT NULL, default true; 0153. Open to chat (CUSTOMER CHAT RULE point 0): off, the customer is
--      left out of every people list, nobody can ask them to chat, they cannot ask anyone, and the requests waiting for
--      them are declined when they turn it off. Chats already accepted stay. Every account starts on, as before 0153.
--      Why (owner, 2026-11-28): a customer who wants a quiet evening must not be bothered, without having to drop their
--      nickname, which gift wishes need. Example: Lana turns chat off on Friday; at table 4 nobody sees her in the list.)
--   -is_deleted (boolean, default false. soft-delete: preserves order history, business_customer rows)
--   -deleted_at (timestamp, nullable. filled when is_deleted → true)
--   -created_at (timestamptz, NOT NULL, default now(). When the account was made.)
--   -photo_choice (text, 'default' | 'own' | 'none'; 0148. The customer's picture on Account, the phone's Account tab and
--      the top bar: 'default' = Fasolya's own illustration (every new account starts with it, owner 2026-11-27), 'own' =
--      their uploaded photo (photo_path), 'none' = their initials. Why: the app is theirs, and a face says at a glance
--      whose account is open; a customer who wants no picture can say so.)
--   -photo_path (text, NULL unless 'own'. Where their photo is: '<their id>/<random id>.webp' in the private bucket
--      'customer-photos', which only they can read or write (its storage policies). set_my_photo checks the file is there.)
-- TRIGGERS:      none
-- FUNCTIONS:     rpc/register_customer.sql, rpc/update_my_profile.sql, rpc/set_my_photo.sql, rpc/set_enable_chat.sql,
--                rpc/set_my_customer_language.sql, rpc/set_my_customer_email.sql (0288: the email added after a Face ID sign-up),
--                rpc/list_people_here.sql (reads enable_chat), rpc/delete_customer_account.sql,
--                rpc/request_chat.sql and rpc/block_customer.sql (lock two rows, smaller id first)
-- RULES:
--   CHECK a deleted account keeps no name, email or nickname.
--   CHECK nickname is 1–30 characters when set.
--   CHECK a live account has a name and a nickname, neither blank (customer_complete_check, 0291, NOT VALID). Why (owner,
--     2026-12-12): staff call about a debt by name, and gift wishes and chat show the nickname; asked once at sign-up, never
--     skipped. Example: Sara makes her account with Face ID; before Places opens she writes "Sara Haddad" and "Sara".
--   CHECK the email is never the stand-in of a Face ID account (@passkey.fasolya.com, 0288, PASSKEY SIGN-UP RULE): such an
--     account has no email (NULL) until the customer adds a real one. Why: no inbox receives the stand-in; shown on
--     Account, the customer would think the app knows an email of theirs.
--   Never hard-deleted (SOFT-DELETE RULE); no login writes it directly.
--   PRIMARY KEY (id)
--
--   UNIQUE (email) WHERE is_deleted = false   -- email can be reused after account deletion
--
--   Columns: logins read only id, nickname, color_mode, is_deleted, deleted_at, created_at, never name or
--     email (CUSTOMER NAME READ RULE, 0054); the customer reads their own through get_my_profile.
--   RLS: see policies in RLS section. Staff can only see customers who joined a
--   table or placed an order at their own business (join_table /
--   reservation_order_pending), and never a deleted one; the business's active local server reads the same rows
--   (customer_server_read, 0157), for the Online orders page on the shop PC in hybrid. Customer can see own row,
--   and changes it only through cloud functions (RPC ONLY RULE).

CREATE TABLE public.customer (
  id         uuid         NOT NULL,
  email      varchar(320) NULL,
  name       varchar(200) NULL,
  nickname   varchar(30)  NULL,
  color_mode public.color_mode NOT NULL DEFAULT 'system',
  photo_choice text       NOT NULL DEFAULT 'default',
  photo_path text         NULL,
  enable_chat boolean     NOT NULL DEFAULT true,   -- 0153: open to chat (CUSTOMER CHAT RULE point 0)
  language   varchar(3)   NULL,   -- 0199: the app language this customer chose; NULL = the device's
  is_deleted boolean      NOT NULL DEFAULT false,
  deleted_at timestamptz  NULL,
  created_at timestamptz  NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT customer_pkey PRIMARY KEY (id),
  CONSTRAINT customer_deleted_check CHECK (is_deleted = (deleted_at IS NOT NULL)),
  CONSTRAINT customer_erased_check CHECK (NOT is_deleted OR (email IS NULL AND name IS NULL AND nickname IS NULL)),
  CONSTRAINT customer_nickname_check CHECK (nickname IS NULL OR pg_catalog.char_length(nickname) BETWEEN 1 AND 30),
  -- 0148: the picture: a known choice; a path only with 'own', always in the customer's own folder, a WebP file
  CONSTRAINT customer_photo_choice_check CHECK (photo_choice IN ('default', 'own', 'none')),
  CONSTRAINT customer_photo_path_check CHECK ((photo_choice = 'own') = (photo_path IS NOT NULL)
    AND (photo_path IS NULL OR photo_path ~ ('^' || id::text || '/[0-9a-f-]{36}\.webp$'))),
  -- a deleted account keeps no photo (CUSTOMER ACCOUNT DELETION RULE)
  CONSTRAINT customer_erased_photo_check CHECK (NOT is_deleted OR photo_path IS NULL),
  -- 0199: one of the app's four languages, or none chosen
  CONSTRAINT customer_language_check CHECK (language IN ('en', 'ar', 'syr', 'ku')),
  -- 0288, added NOT VALID (SAFE CONSTRAINT RULE): a Face ID account's stand-in address is never its email (PASSKEY SIGN-UP RULE)
  CONSTRAINT customer_email_real_check CHECK (email IS NULL OR pg_catalog.lower(email) NOT LIKE '%@passkey.fasolya.com'),
  -- 0291, added NOT VALID (SAFE CONSTRAINT RULE): a live account has a name and a nickname, neither blank (owner, 2026-12-12)
  CONSTRAINT customer_complete_check CHECK (is_deleted
    OR (COALESCE(name ~ '[^[:space:]]', false) AND COALESCE(nickname ~ '[^[:space:]]', false)))
);

CREATE UNIQUE INDEX customer_email_key ON public.customer (email) WHERE NOT is_deleted AND email IS NOT NULL;
