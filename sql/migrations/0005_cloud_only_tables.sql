-- 0005_cloud_only_tables
--
-- RUNS ON: cloud
-- WHAT:    Creates the tables of group 3 (CLOUD ONLY, WHERE EACH TABLE EXISTS): customer accounts,
--          saved phones and addresses, table joins, waiting app orders and gift wishes, customer
--          chat and blocks, and the two push subscription tables. RLS on, SELECT for logins
--          (limited by the policies migration), DELETE for the function owner on the ones that may
--          be hard-deleted.
-- WHY:     Customers always talk to the cloud; the local server never has these tables (an empty
--          copy there could be read by mistake and find nothing, Database rules 3).
-- MATCHES: sql/tables/<name>.sql for each table below.

-- customer (sql/tables/customer.sql)
CREATE TABLE public.customer (
  id         uuid         NOT NULL,
  email      varchar(320) NULL,
  name       varchar(200) NULL,
  nickname   varchar(30)  NULL,
  theme_id   varchar(60)  NULL,
  color_mode public.color_mode NOT NULL DEFAULT 'system',
  is_deleted boolean      NOT NULL DEFAULT false,
  deleted_at timestamptz  NULL,
  created_at timestamptz  NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT customer_pkey PRIMARY KEY (id),
  CONSTRAINT customer_deleted_check CHECK (is_deleted = (deleted_at IS NOT NULL)),
  CONSTRAINT customer_erased_check CHECK (NOT is_deleted OR (email IS NULL AND name IS NULL AND nickname IS NULL)),
  CONSTRAINT customer_nickname_check CHECK (nickname IS NULL OR pg_catalog.char_length(nickname) BETWEEN 1 AND 30)
);

CREATE UNIQUE INDEX customer_email_key ON public.customer (email) WHERE NOT is_deleted AND email IS NOT NULL;

-- customer_contact (sql/tables/customer_contact.sql)
CREATE TABLE public.customer_contact (
  id           bigserial   NOT NULL,
  id_customer  uuid        NOT NULL,
  phone_number varchar(30) NOT NULL,
  CONSTRAINT customer_contact_pkey PRIMARY KEY (id),
  CONSTRAINT customer_contact_customer_fkey FOREIGN KEY (id_customer)
    REFERENCES public.customer (id) ON DELETE RESTRICT
);

CREATE INDEX customer_contact_customer_idx ON public.customer_contact (id_customer);

-- customer_location (sql/tables/customer_location.sql)
CREATE TABLE public.customer_location (
  id          bigserial    NOT NULL,
  id_customer uuid         NOT NULL,
  province    varchar(200) NULL,
  city        varchar(200) NOT NULL,
  street      varchar(200) NOT NULL,
  unit_number varchar(200) NULL,
  CONSTRAINT customer_location_pkey PRIMARY KEY (id),
  CONSTRAINT customer_location_customer_fkey FOREIGN KEY (id_customer)
    REFERENCES public.customer (id) ON DELETE RESTRICT
);

CREATE INDEX customer_location_customer_idx ON public.customer_location (id_customer);

-- join_table (sql/tables/join_table.sql)
CREATE TABLE public.join_table (
  id             bigserial   NOT NULL,
  id_business    bigint      NOT NULL,
  id_customer    uuid        NOT NULL,
  id_reservation bigint      NOT NULL,
  is_discharged  boolean     NOT NULL DEFAULT false,
  created_at     timestamptz NOT NULL DEFAULT pg_catalog.now(),
  discharged_at  timestamptz NULL,
  CONSTRAINT join_table_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT join_table_bill_fkey FOREIGN KEY (id_business, id_reservation)
    REFERENCES public.reservation (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT join_table_discharged_check CHECK (is_discharged = (discharged_at IS NOT NULL))
);

CREATE UNIQUE INDEX join_table_one_open_idx ON public.join_table (id_business, id_customer) WHERE NOT is_discharged;
CREATE INDEX join_table_bill_customer_idx ON public.join_table (id_business, id_reservation, id_customer);
CREATE INDEX join_table_customer_idx ON public.join_table (id_customer) WHERE NOT is_discharged;

-- reservation_order_pending (sql/tables/reservation_order_pending.sql)
CREATE TABLE public.reservation_order_pending (
  id                    bigserial     NOT NULL,
  id_business           bigint        NOT NULL,
  id_reservation        bigint        NULL,
  order_group           uuid          NOT NULL,
  order_type            public.order_type NOT NULL,
  id_product            bigint        NOT NULL,
  quantity              numeric(14,3) NOT NULL,
  note                  text          NULL,
  id_customer           uuid          NOT NULL,
  id_contact            bigint        NULL,
  id_customer_location  bigint        NULL,
  delivery_phone        varchar(30)   NULL,
  delivery_address      text          NULL,
  status                public.pending_status NOT NULL DEFAULT 'pending',
  id_staff_approved     bigint        NULL,
  approved_at           timestamptz   NULL,
  rejected_reason       text          NULL,
  is_gift_wish          boolean       NOT NULL DEFAULT false,
  id_reservation_gifter bigint        NULL,
  id_customer_gifter    uuid          NULL,
  created_at            timestamptz   NOT NULL DEFAULT pg_catalog.now(),
  updated_at            timestamptz   NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT reservation_order_pending_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT reservation_order_pending_bill_fkey FOREIGN KEY (id_business, id_reservation)
    REFERENCES public.reservation (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_order_pending_gifter_bill_fkey FOREIGN KEY (id_business, id_reservation_gifter)
    REFERENCES public.reservation (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_order_pending_product_fkey FOREIGN KEY (id_business, id_product)
    REFERENCES public.product (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_order_pending_staff_fkey FOREIGN KEY (id_business, id_staff_approved)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_order_pending_quantity_check CHECK (quantity > 0),
  CONSTRAINT reservation_order_pending_status_check CHECK (
    status = 'pending'
    OR (status = 'approved' AND id_staff_approved IS NOT NULL AND approved_at IS NOT NULL)
    OR (status = 'rejected' AND id_staff_approved IS NOT NULL AND approved_at IS NOT NULL AND rejected_reason IS NOT NULL)
    OR (status = 'expired' AND id_customer_gifter IS NULL)
    OR (status = 'cancelled' AND id_customer_gifter IS NULL)),
  CONSTRAINT reservation_order_pending_wish_check CHECK (
    NOT is_gift_wish OR (order_type = 'on_site' AND id_reservation IS NOT NULL AND quantity = 1)),
  CONSTRAINT reservation_order_pending_gifter_pair_check CHECK ((id_reservation_gifter IS NULL) = (id_customer_gifter IS NULL)),
  CONSTRAINT reservation_order_pending_gifter_wish_check CHECK (is_gift_wish OR id_customer_gifter IS NULL),
  CONSTRAINT reservation_order_pending_not_self_check CHECK (id_customer_gifter IS NULL OR id_customer_gifter <> id_customer),
  CONSTRAINT reservation_order_pending_not_own_bill_check CHECK (id_reservation_gifter IS NULL OR id_reservation_gifter <> id_reservation),
  CONSTRAINT reservation_order_pending_delivery_check CHECK (
    order_type <> 'delivery'
    OR (id_contact IS NOT NULL AND id_customer_location IS NOT NULL
        AND delivery_phone IS NOT NULL AND delivery_address IS NOT NULL))
);

CREATE UNIQUE INDEX reservation_order_pending_one_wish_idx ON public.reservation_order_pending (id_business, id_customer)
  WHERE is_gift_wish AND status = 'pending';
CREATE INDEX reservation_order_pending_group_idx ON public.reservation_order_pending (id_business, order_group);
CREATE INDEX reservation_order_pending_waiting_idx ON public.reservation_order_pending (id_business, created_at)
  WHERE status = 'pending';
CREATE INDEX reservation_order_pending_customer_idx ON public.reservation_order_pending (id_customer);

-- customer_chat (sql/tables/customer_chat.sql)
CREATE TABLE public.customer_chat (
  id                       bigserial   NOT NULL,
  id_business              bigint      NOT NULL,
  id_customer_requester    uuid        NOT NULL,
  id_customer_receiver     uuid        NOT NULL,
  id_reservation_requester bigint      NOT NULL,
  id_reservation_receiver  bigint      NOT NULL,
  status                   public.chat_status NOT NULL DEFAULT 'requested',
  created_at               timestamptz NOT NULL DEFAULT pg_catalog.now(),
  answered_at              timestamptz NULL,
  CONSTRAINT customer_chat_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT customer_chat_requester_bill_fkey FOREIGN KEY (id_business, id_reservation_requester)
    REFERENCES public.reservation (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT customer_chat_receiver_bill_fkey FOREIGN KEY (id_business, id_reservation_receiver)
    REFERENCES public.reservation (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT customer_chat_not_self_check CHECK (id_customer_requester <> id_customer_receiver),
  CONSTRAINT customer_chat_answered_check CHECK ((status = 'requested') = (answered_at IS NULL))
);

CREATE UNIQUE INDEX customer_chat_pair_idx ON public.customer_chat (id_business,
  LEAST(id_customer_requester, id_customer_receiver), GREATEST(id_customer_requester, id_customer_receiver));
CREATE INDEX customer_chat_receiver_idx ON public.customer_chat (id_business, id_customer_receiver);

-- customer_chat_message (sql/tables/customer_chat_message.sql)
CREATE TABLE public.customer_chat_message (
  id                 bigserial   NOT NULL,
  id_business        bigint      NOT NULL,
  id_customer_chat   bigint      NOT NULL,
  id_customer_sender uuid        NOT NULL,
  body               text        NOT NULL,
  created_at         timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT customer_chat_message_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT customer_chat_message_chat_fkey FOREIGN KEY (id_business, id_customer_chat)
    REFERENCES public.customer_chat (id_business, id) ON DELETE CASCADE,
  CONSTRAINT customer_chat_message_body_check CHECK (pg_catalog.char_length(body) BETWEEN 1 AND 1000)
);

CREATE INDEX customer_chat_message_chat_idx ON public.customer_chat_message (id_business, id_customer_chat, created_at);

-- customer_block (sql/tables/customer_block.sql)
CREATE TABLE public.customer_block (
  id                  bigserial   NOT NULL,
  id_customer_blocker uuid        NOT NULL,
  id_customer_blocked uuid        NOT NULL,
  created_at          timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT customer_block_pkey PRIMARY KEY (id),
  CONSTRAINT customer_block_pair_key UNIQUE (id_customer_blocker, id_customer_blocked),
  CONSTRAINT customer_block_not_self_check CHECK (id_customer_blocker <> id_customer_blocked)
);

CREATE INDEX customer_block_blocked_idx ON public.customer_block (id_customer_blocked);

-- staff_push_subscription (sql/tables/staff_push_subscription.sql)
CREATE TABLE public.staff_push_subscription (
  id          bigserial   NOT NULL,
  id_business bigint      NOT NULL,
  id_staff    bigint      NOT NULL,
  endpoint    text        NOT NULL,
  p256dh      text        NOT NULL,
  auth_secret text        NOT NULL,
  language    varchar(3)  NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT staff_push_subscription_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT staff_push_subscription_endpoint_key UNIQUE (endpoint),
  CONSTRAINT staff_push_subscription_staff_fkey FOREIGN KEY (id_business, id_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT staff_push_subscription_language_check CHECK (language IN ('en', 'ar', 'syr', 'ku'))
);

-- customer_push_subscription (sql/tables/customer_push_subscription.sql)
CREATE TABLE public.customer_push_subscription (
  id          bigserial   NOT NULL,
  id_customer uuid        NOT NULL,
  endpoint    text        NOT NULL,
  p256dh      text        NOT NULL,
  auth_secret text        NOT NULL,
  language    varchar(3)  NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT customer_push_subscription_pkey PRIMARY KEY (id),
  CONSTRAINT customer_push_subscription_endpoint_key UNIQUE (endpoint),
  CONSTRAINT customer_push_subscription_customer_fkey FOREIGN KEY (id_customer)
    REFERENCES public.customer (id) ON DELETE RESTRICT,
  CONSTRAINT customer_push_subscription_language_check CHECK (language IN ('en', 'ar', 'syr', 'ku'))
);

ALTER TABLE public.customer ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.customer_contact ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.customer_location ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.join_table ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.reservation_order_pending ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.customer_chat ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.customer_chat_message ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.customer_block ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.staff_push_subscription ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.customer_push_subscription ENABLE ROW LEVEL SECURITY;


GRANT SELECT ON public.customer, public.customer_contact, public.customer_location, public.join_table, public.reservation_order_pending, public.customer_chat, public.customer_chat_message, public.customer_block, public.staff_push_subscription, public.customer_push_subscription TO authenticated;


-- "May be hard-deleted" list (SOFT-DELETE RULE), each only in its case, checked by its function.
GRANT DELETE ON public.customer_contact, public.customer_location, public.customer_chat,
  public.customer_chat_message, public.customer_block, public.staff_push_subscription,
  public.customer_push_subscription TO fasolya_api;
