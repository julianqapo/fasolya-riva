-- 0004_synced_tables
--
-- RUNS ON: both
-- WHAT:    Creates the 36 tables of group 1 (BOTH, SYNCED, WHERE EACH TABLE EXISTS), in the order
--          their foreign keys need, turns on RLS on each, gives logins SELECT (limited by the
--          policies of a later migration; on staff, every column except password_hash), and gives
--          the function owner DELETE on the tables of the "may be hard-deleted" list only.
-- WHY:     These are the POS's own records. The local server copies every change to the cloud
--          (sync_queue, local only); the triggers that do it come in a later migration.
-- MATCHES: sql/tables/<name>.sql for each table below.

-- currency (sql/tables/currency.sql)
CREATE TABLE public.currency (
  id             bigserial   NOT NULL,
  id_business    bigint      NOT NULL,
  code           varchar(3)  NOT NULL,
  symbol         varchar(10) NOT NULL,
  decimal_places integer     NOT NULL,
  is_base        boolean     NOT NULL DEFAULT false,
  is_active      boolean     NOT NULL DEFAULT true,
  created_at     timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT currency_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT currency_code_key UNIQUE (id_business, code),
  CONSTRAINT currency_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT currency_decimal_places_check CHECK (decimal_places BETWEEN 0 AND 4),
  CONSTRAINT currency_code_format_check CHECK (code ~ '^[A-Z]{3}$')
);

CREATE UNIQUE INDEX currency_one_base_idx ON public.currency (id_business) WHERE is_base;

-- staff (sql/tables/staff.sql)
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

-- access_permission (sql/tables/access_permission.sql)
CREATE TABLE public.access_permission (
  id             bigserial   NOT NULL,
  id_business    bigint      NOT NULL,
  id_staff       bigint      NOT NULL,
  id_access_list bigint      NOT NULL,
  is_active      boolean     NOT NULL DEFAULT true,
  created_at     timestamptz NOT NULL DEFAULT pg_catalog.now(),
  updated_at     timestamptz NULL,
  CONSTRAINT access_permission_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT access_permission_staff_list_key UNIQUE (id_business, id_staff, id_access_list),
  CONSTRAINT access_permission_staff_fkey FOREIGN KEY (id_business, id_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT access_permission_list_fkey FOREIGN KEY (id_access_list)
    REFERENCES public.access_list (id) ON DELETE RESTRICT
);

-- exchange_rate (sql/tables/exchange_rate.sql)
CREATE TABLE public.exchange_rate (
  id               bigserial      NOT NULL,
  id_business      bigint         NOT NULL,
  id_currency_from bigint         NOT NULL,
  id_currency_to   bigint         NOT NULL,
  rate             numeric(30,15) NOT NULL,
  updated_at       timestamptz    NOT NULL DEFAULT pg_catalog.now(),
  updated_by_staff bigint         NULL,
  CONSTRAINT exchange_rate_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT exchange_rate_pair_key UNIQUE (id_business, id_currency_from, id_currency_to),
  CONSTRAINT exchange_rate_from_fkey FOREIGN KEY (id_business, id_currency_from)
    REFERENCES public.currency (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT exchange_rate_to_fkey FOREIGN KEY (id_business, id_currency_to)
    REFERENCES public.currency (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT exchange_rate_staff_fkey FOREIGN KEY (id_business, updated_by_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT exchange_rate_rate_check CHECK (rate > 0),
  CONSTRAINT exchange_rate_pair_check CHECK (id_currency_from <> id_currency_to)
);

-- exchange_rate_history (sql/tables/exchange_rate_history.sql)
CREATE TABLE public.exchange_rate_history (
  id               bigserial      NOT NULL,
  id_business      bigint         NOT NULL,
  id_currency_from bigint         NOT NULL,
  id_currency_to   bigint         NOT NULL,
  rate             numeric(30,15) NOT NULL,
  id_staff         bigint         NULL,
  changed_at       timestamptz    NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT exchange_rate_history_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT exchange_rate_history_from_fkey FOREIGN KEY (id_business, id_currency_from)
    REFERENCES public.currency (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT exchange_rate_history_to_fkey FOREIGN KEY (id_business, id_currency_to)
    REFERENCES public.currency (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT exchange_rate_history_staff_fkey FOREIGN KEY (id_business, id_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT exchange_rate_history_rate_check CHECK (rate > 0)
);

CREATE INDEX exchange_rate_history_lookup_idx
  ON public.exchange_rate_history (id_business, id_currency_from, id_currency_to, changed_at);

-- business_summary (sql/tables/business_summary.sql)
CREATE TABLE public.business_summary (
  id            bigserial NOT NULL,
  id_business   bigint    NOT NULL,
  id_currency   bigint    NOT NULL,
  balance       bigint    NOT NULL DEFAULT 0,
  tips          bigint    NOT NULL DEFAULT 0,
  debt          bigint    NOT NULL DEFAULT 0,
  customer_debt bigint    NOT NULL DEFAULT 0,
  CONSTRAINT business_summary_pkey PRIMARY KEY (id_business, id_currency),
  CONSTRAINT business_summary_currency_fkey FOREIGN KEY (id_business, id_currency)
    REFERENCES public.currency (id_business, id) ON DELETE CASCADE
);

-- monthly_business_summary_snapshot (sql/tables/monthly_business_summary_snapshot.sql)
CREATE TABLE public.monthly_business_summary_snapshot (
  id            bigserial   NOT NULL,
  id_business   bigint      NOT NULL,
  id_currency   bigint      NOT NULL,
  balance       bigint      NOT NULL,
  debt          bigint      NOT NULL,
  customer_debt bigint      NOT NULL,
  tips          bigint      NOT NULL,
  period_month  date        NOT NULL,
  created_at    timestamptz NOT NULL DEFAULT pg_catalog.now(),
  updated_at    timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT monthly_business_summary_snapshot_pkey PRIMARY KEY (id_business, id_currency, period_month),
  CONSTRAINT monthly_business_summary_snapshot_currency_fkey FOREIGN KEY (id_business, id_currency)
    REFERENCES public.currency (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT monthly_business_summary_snapshot_month_check
    CHECK (period_month = pg_catalog.date_trunc('month', period_month)::date)
);

-- business_invoice_counter (sql/tables/business_invoice_counter.sql)
CREATE TABLE public.business_invoice_counter (
  id          bigint NOT NULL,
  id_business bigint NOT NULL,
  counter     bigint NOT NULL DEFAULT 0,
  CONSTRAINT business_invoice_counter_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT business_invoice_counter_business_key UNIQUE (id_business),
  CONSTRAINT business_invoice_counter_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT business_invoice_counter_same_id_check CHECK (id = id_business),
  CONSTRAINT business_invoice_counter_counter_check CHECK (counter >= 0)
);

-- place (sql/tables/place.sql)
CREATE TABLE public.place (
  id          bigserial   NOT NULL,
  id_business bigint      NOT NULL,
  number      integer     NOT NULL,
  characters  varchar(10) NULL,
  status      public.place_status NOT NULL DEFAULT 'available',
  is_deleted  boolean     NOT NULL DEFAULT false,
  deleted_at  timestamptz NULL,
  CONSTRAINT place_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT place_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT place_number_check CHECK (number > 0),
  CONSTRAINT place_deleted_check CHECK (is_deleted = (deleted_at IS NOT NULL))
);

-- booking (sql/tables/booking.sql)
CREATE TABLE public.booking (
  id           bigserial    NOT NULL,
  id_business  bigint       NOT NULL,
  id_place     bigint       NULL,
  id_customer  uuid         NULL,
  booker_name  varchar(200) NULL,
  booker_phone varchar(30)  NULL,
  booked_for   timestamptz  NOT NULL,
  people_count integer      NULL,
  status       public.booking_status NOT NULL DEFAULT 'pending',
  arrived_at   timestamptz  NULL,
  departure_at timestamptz  NULL,
  cancelled_at timestamptz  NULL,
  id_staff     bigint       NULL,
  note         text         NULL,
  created_at   timestamptz  NOT NULL DEFAULT pg_catalog.now(),
  updated_at   timestamptz  NULL,
  CONSTRAINT booking_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT booking_place_fkey FOREIGN KEY (id_business, id_place)
    REFERENCES public.place (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT booking_staff_fkey FOREIGN KEY (id_business, id_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT booking_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT booking_booker_known_check
    CHECK (id_customer IS NOT NULL OR booker_name IS NOT NULL OR booker_phone IS NOT NULL),
  CONSTRAINT booking_no_copy_check
    CHECK (id_customer IS NULL OR (booker_name IS NULL AND booker_phone IS NULL)),
  CONSTRAINT booking_arrived_check CHECK ((status = 'arrived') = (arrived_at IS NOT NULL)),
  CONSTRAINT booking_cancelled_check
    CHECK ((status IN ('cancelled', 'no_show')) = (cancelled_at IS NOT NULL)),
  CONSTRAINT booking_departure_check CHECK (departure_at IS NULL OR departure_at > booked_for),
  CONSTRAINT booking_people_check CHECK (people_count IS NULL OR people_count > 0)
);

CREATE INDEX booking_place_time_idx ON public.booking (id_business, id_place, booked_for);

-- menu (sql/tables/menu.sql)
CREATE TABLE public.menu (
  id          bigserial   NOT NULL,
  id_business bigint      NOT NULL,
  name        jsonb       NOT NULL,
  is_deleted  boolean     NOT NULL DEFAULT false,
  deleted_at  timestamptz NULL,
  CONSTRAINT menu_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT menu_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT menu_name_languages_check CHECK (name ?& ARRAY['en', 'ar', 'syr', 'ku']),
  CONSTRAINT menu_deleted_check CHECK (is_deleted = (deleted_at IS NOT NULL))
);

-- menu_printer (sql/tables/menu_printer.sql)
CREATE TABLE public.menu_printer (
  id           bigserial    NOT NULL,
  id_business  bigint       NOT NULL,
  id_menu      bigint       NOT NULL,
  printer_name varchar(200) NOT NULL,
  CONSTRAINT menu_printer_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT menu_printer_menu_key UNIQUE (id_business, id_menu, printer_name),
  CONSTRAINT menu_printer_menu_fkey FOREIGN KEY (id_business, id_menu)
    REFERENCES public.menu (id_business, id) ON DELETE RESTRICT
);

-- product (sql/tables/product.sql)
CREATE TABLE public.product (
  id          bigserial     NOT NULL,
  id_business bigint        NOT NULL,
  id_menu     bigint        NOT NULL,
  name        jsonb         NOT NULL,
  is_active   boolean       NOT NULL DEFAULT true,
  is_deleted  boolean       NOT NULL DEFAULT false,
  deleted_at  timestamptz   NULL,
  unit        public.product_unit NOT NULL,
  item_left   numeric(14,3) NOT NULL DEFAULT 0,
  is_prepared boolean       NOT NULL,
  CONSTRAINT product_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT product_menu_fkey FOREIGN KEY (id_business, id_menu)
    REFERENCES public.menu (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT product_name_languages_check CHECK (name ?& ARRAY['en', 'ar', 'syr', 'ku']),
  CONSTRAINT product_deleted_check CHECK (is_deleted = (deleted_at IS NOT NULL)),
  CONSTRAINT product_item_left_check CHECK (item_left >= 0),
  CONSTRAINT product_prepared_no_stock_check CHECK (NOT is_prepared OR item_left = 0)
);

-- product_price (sql/tables/product_price.sql)
CREATE TABLE public.product_price (
  id               bigserial   NOT NULL,
  id_business      bigint      NOT NULL,
  id_product       bigint      NOT NULL,
  price            bigint      NOT NULL,
  updated_at       timestamptz NOT NULL DEFAULT pg_catalog.now(),
  updated_by_staff bigint      NULL,
  CONSTRAINT product_price_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT product_price_product_key UNIQUE (id_business, id_product),
  CONSTRAINT product_price_product_fkey FOREIGN KEY (id_business, id_product)
    REFERENCES public.product (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT product_price_staff_fkey FOREIGN KEY (id_business, updated_by_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT product_price_price_check CHECK (price >= 0)
);

-- product_price_history (sql/tables/product_price_history.sql)
CREATE TABLE public.product_price_history (
  id          bigserial   NOT NULL,
  id_business bigint      NOT NULL,
  id_product  bigint      NOT NULL,
  price       bigint      NOT NULL,
  id_staff    bigint      NULL,
  changed_at  timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT product_price_history_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT product_price_history_product_fkey FOREIGN KEY (id_business, id_product)
    REFERENCES public.product (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT product_price_history_staff_fkey FOREIGN KEY (id_business, id_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT product_price_history_price_check CHECK (price >= 0)
);

CREATE INDEX product_price_history_lookup_idx
  ON public.product_price_history (id_business, id_product, changed_at);

-- product_img (sql/tables/product_img.sql)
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

-- product_prep (sql/tables/product_prep.sql)
CREATE TABLE public.product_prep (
  id          bigserial NOT NULL,
  id_business bigint    NOT NULL,
  id_product  bigint    NOT NULL,
  cost        bigint    NOT NULL,
  CONSTRAINT product_prep_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT product_prep_product_key UNIQUE (id_business, id_product),
  CONSTRAINT product_prep_product_fkey FOREIGN KEY (id_business, id_product)
    REFERENCES public.product (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT product_prep_cost_check CHECK (cost >= 0)
);

-- supplier (sql/tables/supplier.sql)
CREATE TABLE public.supplier (
  id          bigserial    NOT NULL,
  id_business bigint       NOT NULL,
  name        varchar(200) NOT NULL,
  email       varchar(320) NULL,
  is_active   boolean      NOT NULL DEFAULT true,
  is_deleted  boolean      NOT NULL DEFAULT false,
  deleted_at  timestamptz  NULL,
  CONSTRAINT supplier_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT supplier_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT supplier_deleted_check CHECK (is_deleted = (deleted_at IS NOT NULL))
);

CREATE UNIQUE INDEX supplier_email_key ON public.supplier (id_business, email)
  WHERE NOT is_deleted AND email IS NOT NULL;

-- business_supplier_summary (sql/tables/business_supplier_summary.sql)
CREATE TABLE public.business_supplier_summary (
  id             bigserial NOT NULL,
  id_business    bigint    NOT NULL,
  id_supplier    bigint    NOT NULL,
  id_currency    bigint    NOT NULL,
  total_due      bigint    NOT NULL DEFAULT 0,
  total_due_base bigint    NOT NULL DEFAULT 0,
  CONSTRAINT business_supplier_summary_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT business_supplier_summary_key UNIQUE (id_business, id_supplier, id_currency),
  CONSTRAINT business_supplier_summary_supplier_fkey FOREIGN KEY (id_business, id_supplier)
    REFERENCES public.supplier (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT business_supplier_summary_currency_fkey FOREIGN KEY (id_business, id_currency)
    REFERENCES public.currency (id_business, id) ON DELETE CASCADE
);

-- expenditure_type (sql/tables/expenditure_type.sql)
CREATE TABLE public.expenditure_type (
  id          bigserial    NOT NULL,
  id_business bigint       NOT NULL,
  name        varchar(200) NOT NULL,
  is_deleted  boolean      NOT NULL DEFAULT false,
  deleted_at  timestamptz  NULL,
  CONSTRAINT expenditure_type_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT expenditure_type_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT expenditure_type_deleted_check CHECK (is_deleted = (deleted_at IS NOT NULL))
);

CREATE UNIQUE INDEX expenditure_type_name_key ON public.expenditure_type (id_business, name) WHERE NOT is_deleted;

-- shortcut_order (sql/tables/shortcut_order.sql)
CREATE TABLE public.shortcut_order (
  id          bigserial    NOT NULL,
  id_business bigint       NOT NULL,
  shortcut    varchar(100) NOT NULL,
  CONSTRAINT shortcut_order_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT shortcut_order_key UNIQUE (id_business, shortcut),
  CONSTRAINT shortcut_order_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT
);

-- invoice (sql/tables/invoice.sql)
CREATE TABLE public.invoice (
  id               bigserial      NOT NULL,
  id_business      bigint         NOT NULL,
  id_supplier      bigint         NOT NULL,
  id_currency      bigint         NOT NULL,
  exchange_rate    numeric(30,15) NOT NULL,
  inv_num          bigint         NOT NULL,
  total            bigint         NOT NULL DEFAULT 0,
  total_base       bigint         NOT NULL DEFAULT 0,
  final_total      bigint         NOT NULL DEFAULT 0,
  final_total_base bigint         NOT NULL DEFAULT 0,
  amount_paid      bigint         NOT NULL DEFAULT 0,
  amount_paid_base bigint         NOT NULL DEFAULT 0,
  is_paid          boolean        NOT NULL DEFAULT true,
  created_at       timestamptz    NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT invoice_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT invoice_number_key UNIQUE (id_business, inv_num),
  CONSTRAINT invoice_supplier_fkey FOREIGN KEY (id_business, id_supplier)
    REFERENCES public.supplier (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT invoice_currency_fkey FOREIGN KEY (id_business, id_currency)
    REFERENCES public.currency (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT invoice_rate_check CHECK (exchange_rate > 0)
);

CREATE INDEX invoice_supplier_idx ON public.invoice (id_business, id_supplier, id_currency);

-- invoice_discount (sql/tables/invoice_discount.sql)
CREATE TABLE public.invoice_discount (
  id          bigserial   NOT NULL,
  id_business bigint      NOT NULL,
  id_invoice  bigint      NOT NULL,
  type        public.discount_type NOT NULL,
  value       bigint      NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT invoice_discount_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT invoice_discount_invoice_key UNIQUE (id_business, id_invoice),
  CONSTRAINT invoice_discount_invoice_fkey FOREIGN KEY (id_business, id_invoice)
    REFERENCES public.invoice (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT invoice_discount_value_check CHECK (value > 0 AND (type = 'amount' OR value <= 100))
);

-- invoice_transaction (sql/tables/invoice_transaction.sql)
CREATE TABLE public.invoice_transaction (
  id                         bigserial      NOT NULL,
  id_business                bigint         NOT NULL,
  id_supplier                bigint         NOT NULL,
  id_invoice                 bigint         NOT NULL,
  id_currency                bigint         NOT NULL,
  exchange_rate              numeric(30,15) NOT NULL,
  type                       public.invoice_transaction_type NOT NULL,
  payment_method             public.payment_method NULL,
  amount                     bigint         NOT NULL,
  amount_in_base_currency    bigint         NOT NULL,
  amount_in_invoice_currency bigint         NOT NULL,
  id_staff                   bigint         NOT NULL,
  id_reversed_transaction    bigint         NULL,
  note                       text           NULL,
  created_at                 timestamptz    NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT invoice_transaction_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT invoice_transaction_reversed_key UNIQUE (id_business, id_reversed_transaction),
  CONSTRAINT invoice_transaction_invoice_fkey FOREIGN KEY (id_business, id_invoice)
    REFERENCES public.invoice (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT invoice_transaction_supplier_fkey FOREIGN KEY (id_business, id_supplier)
    REFERENCES public.supplier (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT invoice_transaction_currency_fkey FOREIGN KEY (id_business, id_currency)
    REFERENCES public.currency (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT invoice_transaction_staff_fkey FOREIGN KEY (id_business, id_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT invoice_transaction_reversed_fkey FOREIGN KEY (id_business, id_reversed_transaction)
    REFERENCES public.invoice_transaction (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT invoice_transaction_rate_check CHECK (exchange_rate > 0),
  CONSTRAINT invoice_transaction_amount_sign_check CHECK (
    id_reversed_transaction IS NOT NULL
    OR (type = 'refund' AND amount < 0)
    OR (type <> 'refund' AND amount > 0)),
  CONSTRAINT invoice_transaction_base_sign_check CHECK (
    (amount >= 0 AND amount_in_base_currency >= 0) OR (amount < 0 AND amount_in_base_currency < 0)),
  CONSTRAINT invoice_transaction_settles_sign_check CHECK (
    amount_in_invoice_currency = 0 OR sign(amount_in_invoice_currency) = sign(amount)),
  CONSTRAINT invoice_transaction_method_check CHECK ((type = 'write_off') = (payment_method IS NULL))
);

CREATE INDEX invoice_transaction_invoice_idx ON public.invoice_transaction (id_business, id_invoice);
CREATE INDEX invoice_transaction_created_idx ON public.invoice_transaction (id_business, created_at);

-- product_finish (sql/tables/product_finish.sql)
CREATE TABLE public.product_finish (
  id          bigserial     NOT NULL,
  id_business bigint        NOT NULL,
  id_product  bigint        NOT NULL,
  source      public.batch_source NOT NULL,
  id_invoice  bigint        NULL,
  quantity    numeric(14,3) NOT NULL,
  item_left   numeric(14,3) NOT NULL,
  cost        bigint        NOT NULL,
  cost_base   bigint        NOT NULL,
  expiry_date date          NULL,
  created_at  timestamptz   NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT product_finish_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT product_finish_product_fkey FOREIGN KEY (id_business, id_product)
    REFERENCES public.product (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT product_finish_invoice_fkey FOREIGN KEY (id_business, id_invoice)
    REFERENCES public.invoice (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT product_finish_source_check CHECK ((source = 'purchase') = (id_invoice IS NOT NULL)),
  CONSTRAINT product_finish_quantity_check CHECK (quantity > 0),
  CONSTRAINT product_finish_item_left_check CHECK (item_left >= 0),
  CONSTRAINT product_finish_cost_check CHECK (cost >= 0)
);

CREATE INDEX product_finish_fefo_idx
  ON public.product_finish (id_business, id_product, expiry_date, created_at, id);
CREATE INDEX product_finish_invoice_idx ON public.product_finish (id_business, id_invoice);

-- reservation (sql/tables/reservation.sql)
CREATE TABLE public.reservation (
  id            bigserial   NOT NULL,
  id_business   bigint      NOT NULL,
  order_type    public.order_type NOT NULL,
  id_place      bigint      NULL,
  id_booking    bigint      NULL,
  total         bigint      NOT NULL DEFAULT 0,
  final_total   bigint      NOT NULL DEFAULT 0,
  profit        bigint      NOT NULL DEFAULT 0,
  final_profit  bigint      NOT NULL DEFAULT 0,
  paid          bigint      NOT NULL DEFAULT 0,
  is_paid       boolean     NOT NULL DEFAULT true,
  is_discharged boolean     NOT NULL DEFAULT false,
  discharged_at timestamptz NULL,
  join_token    uuid        NOT NULL DEFAULT gen_random_uuid(),
  created_at    timestamptz NOT NULL DEFAULT pg_catalog.now(),
  updated_at    timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT reservation_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT reservation_place_fkey FOREIGN KEY (id_business, id_place)
    REFERENCES public.place (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_booking_fkey FOREIGN KEY (id_business, id_booking)
    REFERENCES public.booking (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT reservation_discharged_check CHECK (is_discharged = (discharged_at IS NOT NULL))
);

CREATE UNIQUE INDEX reservation_open_place_idx ON public.reservation (id_business, id_place)
  WHERE NOT is_discharged AND id_place IS NOT NULL;
CREATE UNIQUE INDEX reservation_booking_idx ON public.reservation (id_business, id_booking)
  WHERE id_booking IS NOT NULL;
CREATE INDEX reservation_created_idx ON public.reservation (id_business, created_at);

-- reservation_discount (sql/tables/reservation_discount.sql)
CREATE TABLE public.reservation_discount (
  id             bigserial   NOT NULL,
  id_business    bigint      NOT NULL,
  id_reservation bigint      NOT NULL,
  id_staff       bigint      NOT NULL,
  type           public.discount_type NOT NULL,
  value          bigint      NOT NULL,
  created_at     timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT reservation_discount_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT reservation_discount_bill_key UNIQUE (id_business, id_reservation),
  CONSTRAINT reservation_discount_bill_fkey FOREIGN KEY (id_business, id_reservation)
    REFERENCES public.reservation (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_discount_staff_fkey FOREIGN KEY (id_business, id_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_discount_value_check CHECK (value > 0 AND (type = 'amount' OR value <= 100))
);

-- business_customer (sql/tables/business_customer.sql)
CREATE TABLE public.business_customer (
  id           bigserial    NOT NULL,
  id_business  bigint       NOT NULL,
  name         varchar(200) NOT NULL,
  phone_number varchar(30)  NULL,
  id_customer  uuid         NULL,
  note         text         NULL,
  debt         bigint       NOT NULL DEFAULT 0,
  is_active    boolean      NOT NULL DEFAULT true,
  is_deleted   boolean      NOT NULL DEFAULT false,
  deleted_at   timestamptz  NULL,
  created_at   timestamptz  NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT business_customer_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT business_customer_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT business_customer_debt_check CHECK (debt >= 0),
  CONSTRAINT business_customer_deleted_check CHECK (is_deleted = (deleted_at IS NOT NULL)),
  CONSTRAINT business_customer_active_deleted_check CHECK (NOT (is_active AND is_deleted))
);

CREATE UNIQUE INDEX business_customer_customer_key ON public.business_customer (id_business, id_customer)
  WHERE NOT is_deleted AND id_customer IS NOT NULL;
CREATE UNIQUE INDEX business_customer_phone_key ON public.business_customer (id_business, phone_number)
  WHERE NOT is_deleted AND phone_number IS NOT NULL;

-- reservation_order (sql/tables/reservation_order.sql)
CREATE TABLE public.reservation_order (
  id                           bigserial     NOT NULL,
  id_business                  bigint        NOT NULL,
  id_reservation               bigint        NOT NULL,
  id_product                   bigint        NOT NULL,
  quantity                     numeric(14,3) NOT NULL,
  price_buy                    bigint        NOT NULL,
  price_sell                   bigint        NOT NULL,
  note                         text          NULL,
  customer_number              integer       NULL,
  id_staff                     bigint        NULL,
  id_customer                  uuid          NULL,
  id_product_prep              bigint        NULL,
  id_product_finish            bigint        NULL,
  parent_order_id              bigint        NULL,
  is_printed                   boolean       NOT NULL DEFAULT false,
  id_menu                      bigint        NOT NULL,
  is_done                      boolean       NOT NULL DEFAULT false,
  is_deleted                   boolean       NOT NULL DEFAULT false,
  deleted_at                   timestamptz   NULL,
  is_wasted                    boolean       NOT NULL DEFAULT false,
  deleted_by_staff             bigint        NULL,
  id_reservation_order_pending bigint        NULL,
  id_reservation_gift_receiver bigint        NULL,
  created_at                   timestamptz   NOT NULL DEFAULT pg_catalog.now(),
  updated_at                   timestamptz   NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT reservation_order_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT reservation_order_pending_key UNIQUE (id_business, id_reservation_order_pending),
  CONSTRAINT reservation_order_bill_fkey FOREIGN KEY (id_business, id_reservation)
    REFERENCES public.reservation (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_order_product_fkey FOREIGN KEY (id_business, id_product)
    REFERENCES public.product (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_order_prep_fkey FOREIGN KEY (id_business, id_product_prep)
    REFERENCES public.product_prep (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_order_batch_fkey FOREIGN KEY (id_business, id_product_finish)
    REFERENCES public.product_finish (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_order_parent_fkey FOREIGN KEY (id_business, parent_order_id)
    REFERENCES public.reservation_order (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_order_menu_fkey FOREIGN KEY (id_business, id_menu)
    REFERENCES public.menu (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_order_staff_fkey FOREIGN KEY (id_business, id_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_order_deleted_by_fkey FOREIGN KEY (id_business, deleted_by_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_order_gift_fkey FOREIGN KEY (id_business, id_reservation_gift_receiver)
    REFERENCES public.reservation (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_order_one_source_check
    CHECK ((id_product_prep IS NULL) <> (id_product_finish IS NULL)),
  CONSTRAINT reservation_order_quantity_check CHECK (quantity > 0),
  CONSTRAINT reservation_order_price_check CHECK (price_buy >= 0 AND price_sell >= 0),
  CONSTRAINT reservation_order_wasted_check CHECK (NOT is_wasted OR is_deleted),
  CONSTRAINT reservation_order_deleted_check CHECK (is_deleted = (deleted_at IS NOT NULL))
);

CREATE INDEX reservation_order_bill_idx ON public.reservation_order (id_business, id_reservation);
CREATE INDEX reservation_order_parent_idx ON public.reservation_order (id_business, parent_order_id);
CREATE INDEX reservation_order_unprinted_idx ON public.reservation_order (id_business, created_at)
  WHERE NOT is_printed;

-- product_finish_movement (sql/tables/product_finish_movement.sql)
CREATE TABLE public.product_finish_movement (
  id                   bigserial     NOT NULL,
  id_business          bigint        NOT NULL,
  id_product_finish    bigint        NOT NULL,
  type                 public.movement_type NOT NULL,
  quantity             numeric(14,3) NOT NULL,
  id_reservation_order bigint        NULL,
  id_staff             bigint        NULL,
  id_reversed_movement bigint        NULL,
  note                 text          NULL,
  created_at           timestamptz   NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT product_finish_movement_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT product_finish_movement_reversed_key UNIQUE (id_business, id_reversed_movement),
  CONSTRAINT product_finish_movement_batch_fkey FOREIGN KEY (id_business, id_product_finish)
    REFERENCES public.product_finish (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT product_finish_movement_line_fkey FOREIGN KEY (id_business, id_reservation_order)
    REFERENCES public.reservation_order (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT product_finish_movement_staff_fkey FOREIGN KEY (id_business, id_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT product_finish_movement_reversed_fkey FOREIGN KEY (id_business, id_reversed_movement)
    REFERENCES public.product_finish_movement (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT product_finish_movement_sign_check CHECK (
    (id_reversed_movement IS NULL AND quantity > 0) OR (id_reversed_movement IS NOT NULL AND quantity < 0))
);

CREATE INDEX product_finish_movement_batch_idx ON public.product_finish_movement (id_business, id_product_finish);
CREATE INDEX product_finish_movement_line_idx ON public.product_finish_movement (id_business, id_reservation_order);
CREATE INDEX product_finish_movement_created_idx ON public.product_finish_movement (id_business, created_at);

-- reservation_transaction (sql/tables/reservation_transaction.sql)
CREATE TABLE public.reservation_transaction (
  id                       bigserial      NOT NULL,
  id_business              bigint         NOT NULL,
  id_reservation           bigint         NOT NULL,
  id_currency              bigint         NOT NULL,
  exchange_rate            numeric(30,15) NOT NULL,
  type                     public.reservation_transaction_type NOT NULL,
  payment_method           public.payment_method NULL,
  is_change                boolean        NOT NULL DEFAULT false,
  id_payment_transaction   bigint         NULL,
  amount                   bigint         NOT NULL,
  amount_in_base_currency  bigint         NOT NULL,
  id_business_customer     bigint         NULL,
  id_staff                 bigint         NULL,
  id_reversed_transaction  bigint         NULL,
  id_corrected_transaction bigint         NULL,
  note                     text           NULL,
  created_at               timestamptz    NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT reservation_transaction_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT reservation_transaction_reversed_key UNIQUE (id_business, id_reversed_transaction),
  CONSTRAINT reservation_transaction_bill_fkey FOREIGN KEY (id_business, id_reservation)
    REFERENCES public.reservation (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_transaction_currency_fkey FOREIGN KEY (id_business, id_currency)
    REFERENCES public.currency (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_transaction_customer_fkey FOREIGN KEY (id_business, id_business_customer)
    REFERENCES public.business_customer (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_transaction_staff_fkey FOREIGN KEY (id_business, id_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_transaction_payment_fkey FOREIGN KEY (id_business, id_payment_transaction)
    REFERENCES public.reservation_transaction (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_transaction_reversed_fkey FOREIGN KEY (id_business, id_reversed_transaction)
    REFERENCES public.reservation_transaction (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_transaction_corrected_fkey FOREIGN KEY (id_business, id_corrected_transaction)
    REFERENCES public.reservation_transaction (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_transaction_rate_check CHECK (exchange_rate > 0),
  CONSTRAINT reservation_transaction_amount_sign_check CHECK (
    id_reversed_transaction IS NOT NULL
    OR (type = 'refund' AND amount < 0)
    OR (type IN ('debt', 'write_off', 'debt_write_off') AND amount <> 0)
    OR (type NOT IN ('refund', 'debt', 'write_off', 'debt_write_off') AND amount > 0)),
  CONSTRAINT reservation_transaction_base_sign_check CHECK (
    (amount >= 0 AND amount_in_base_currency >= 0) OR (amount < 0 AND amount_in_base_currency < 0)),
  CONSTRAINT reservation_transaction_customer_check CHECK (
    (type IN ('debt', 'debt_payment', 'debt_write_off')) = (id_business_customer IS NOT NULL)),
  CONSTRAINT reservation_transaction_method_check CHECK (
    (type IN ('write_off', 'debt', 'debt_write_off')) = (payment_method IS NULL)),
  CONSTRAINT reservation_transaction_change_cash_check CHECK (
    NOT is_change OR (type = 'refund' AND payment_method = 'cash')),
  CONSTRAINT reservation_transaction_change_link_check CHECK (is_change = (id_payment_transaction IS NOT NULL))
);

CREATE INDEX reservation_transaction_bill_idx ON public.reservation_transaction (id_business, id_reservation);
CREATE INDEX reservation_transaction_customer_idx ON public.reservation_transaction (id_business, id_business_customer);
CREATE INDEX reservation_transaction_created_idx ON public.reservation_transaction (id_business, created_at);

-- expenditure (sql/tables/expenditure.sql)
CREATE TABLE public.expenditure (
  id                      bigserial      NOT NULL,
  id_business             bigint         NOT NULL,
  id_expenditure_type     bigint         NOT NULL,
  id_currency             bigint         NOT NULL,
  exchange_rate           numeric(30,15) NOT NULL,
  amount                  bigint         NOT NULL,
  amount_in_base_currency bigint         NOT NULL,
  payment_method          public.payment_method NOT NULL,
  id_staff                bigint         NOT NULL,
  id_staff_receiver       bigint         NULL,
  id_reversed_transaction bigint         NULL,
  recipient_name          varchar(200)   NULL,
  note                    text           NULL,
  created_at              timestamptz    NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT expenditure_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT expenditure_reversed_key UNIQUE (id_business, id_reversed_transaction),
  CONSTRAINT expenditure_type_fkey FOREIGN KEY (id_business, id_expenditure_type)
    REFERENCES public.expenditure_type (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT expenditure_currency_fkey FOREIGN KEY (id_business, id_currency)
    REFERENCES public.currency (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT expenditure_staff_fkey FOREIGN KEY (id_business, id_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT expenditure_receiver_fkey FOREIGN KEY (id_business, id_staff_receiver)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT expenditure_reversed_fkey FOREIGN KEY (id_business, id_reversed_transaction)
    REFERENCES public.expenditure (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT expenditure_rate_check CHECK (exchange_rate > 0),
  CONSTRAINT expenditure_amount_sign_check CHECK (
    (id_reversed_transaction IS NULL AND amount > 0) OR (id_reversed_transaction IS NOT NULL AND amount < 0)),
  CONSTRAINT expenditure_base_sign_check CHECK (
    (amount >= 0 AND amount_in_base_currency >= 0) OR (amount < 0 AND amount_in_base_currency < 0)),
  CONSTRAINT expenditure_recipient_check CHECK (id_staff_receiver IS NOT NULL OR recipient_name IS NOT NULL)
);

CREATE INDEX expenditure_created_idx ON public.expenditure (id_business, created_at);

-- add_take_money (sql/tables/add_take_money.sql)
CREATE TABLE public.add_take_money (
  id                      bigserial      NOT NULL,
  id_business             bigint         NOT NULL,
  id_currency             bigint         NOT NULL,
  exchange_rate           numeric(30,15) NOT NULL,
  id_staff                bigint         NOT NULL,
  amount                  bigint         NOT NULL,
  amount_in_base_currency bigint         NOT NULL,
  id_reversed_transaction bigint         NULL,
  is_tip_payout           boolean        NOT NULL DEFAULT false,
  note                    text           NULL,
  created_at              timestamptz    NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT add_take_money_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT add_take_money_reversed_key UNIQUE (id_business, id_reversed_transaction),
  CONSTRAINT add_take_money_currency_fkey FOREIGN KEY (id_business, id_currency)
    REFERENCES public.currency (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT add_take_money_staff_fkey FOREIGN KEY (id_business, id_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT add_take_money_reversed_fkey FOREIGN KEY (id_business, id_reversed_transaction)
    REFERENCES public.add_take_money (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT add_take_money_rate_check CHECK (exchange_rate > 0),
  CONSTRAINT add_take_money_amount_check CHECK (amount <> 0),
  CONSTRAINT add_take_money_base_sign_check CHECK (
    (amount >= 0 AND amount_in_base_currency >= 0) OR (amount < 0 AND amount_in_base_currency < 0)),
  CONSTRAINT add_take_money_tip_check CHECK (NOT is_tip_payout OR amount < 0 OR id_reversed_transaction IS NOT NULL)
);

CREATE INDEX add_take_money_created_idx ON public.add_take_money (id_business, created_at);

-- customer_order_tracking (sql/tables/customer_order_tracking.sql)
CREATE TABLE public.customer_order_tracking (
  id               bigserial   NOT NULL,
  id_business      bigint      NOT NULL,
  id_reservation   bigint      NOT NULL,
  order_type       public.order_type NOT NULL,
  status           public.order_step NULL,
  id_customer      uuid        NOT NULL,
  delivery_phone   varchar(30) NULL,
  delivery_address text        NULL,
  CONSTRAINT customer_order_tracking_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT customer_order_tracking_bill_key UNIQUE (id_business, id_reservation),
  CONSTRAINT customer_order_tracking_bill_fkey FOREIGN KEY (id_business, id_reservation)
    REFERENCES public.reservation (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT customer_order_tracking_type_check CHECK (order_type <> 'on_site'),
  CONSTRAINT customer_order_tracking_delivery_check CHECK (
    order_type = 'takeaway' OR (delivery_phone IS NOT NULL AND delivery_address IS NOT NULL))
);

CREATE INDEX customer_order_tracking_customer_idx ON public.customer_order_tracking (id_customer);

-- order_status (sql/tables/order_status.sql)
CREATE TABLE public.order_status (
  id                         bigserial   NOT NULL,
  id_business                bigint      NOT NULL,
  id_customer_order_tracking bigint      NOT NULL,
  status                     public.order_step NOT NULL,
  cancel_reason              text        NULL,
  created_at                 timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT order_status_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT order_status_tracking_fkey FOREIGN KEY (id_business, id_customer_order_tracking)
    REFERENCES public.customer_order_tracking (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT order_status_reason_check CHECK ((status = 'cancelled') = (cancel_reason IS NOT NULL))
);

CREATE INDEX order_status_tracking_idx ON public.order_status (id_business, id_customer_order_tracking);

-- log (sql/tables/log.sql)
CREATE TABLE public.log (
  id          bigserial   NOT NULL,
  id_business bigint      NOT NULL,
  table_name  varchar(60) NOT NULL,
  record_id   bigint      NOT NULL,
  action      public.log_action NOT NULL,
  details     jsonb       NOT NULL,
  id_staff    bigint      NULL,
  id_customer uuid        NULL,
  created_at  timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT log_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT log_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT log_staff_fkey FOREIGN KEY (id_business, id_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT log_one_actor_check CHECK (id_staff IS NULL OR id_customer IS NULL)
);

CREATE INDEX log_record_idx ON public.log (id_business, table_name, record_id);
CREATE INDEX log_created_idx ON public.log (id_business, created_at);

-- RLS on every table (no policy yet: nothing is readable by a login until the policies migration).
ALTER TABLE public.currency ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.staff ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.access_permission ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.exchange_rate ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.exchange_rate_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.business_summary ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.monthly_business_summary_snapshot ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.business_invoice_counter ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.place ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.booking ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.menu ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.menu_printer ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.product ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.product_price ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.product_price_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.product_img ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.product_prep ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.supplier ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.business_supplier_summary ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.expenditure_type ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.shortcut_order ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.invoice ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.invoice_discount ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.invoice_transaction ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.product_finish ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.reservation ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.reservation_discount ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.business_customer ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.reservation_order ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.product_finish_movement ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.reservation_transaction ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.expenditure ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.add_take_money ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.customer_order_tracking ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.order_status ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.log ENABLE ROW LEVEL SECURITY;


-- Logins read through RLS only. Staff: every column except password_hash (PASSWORD HASH RULE);
-- a column added to staff later is added to this list in the same migration.
GRANT SELECT ON public.currency, public.access_permission, public.exchange_rate, public.exchange_rate_history, public.business_summary, public.monthly_business_summary_snapshot, public.business_invoice_counter, public.place, public.booking, public.menu, public.menu_printer, public.product, public.product_price, public.product_price_history, public.product_img, public.product_prep, public.supplier, public.business_supplier_summary, public.expenditure_type, public.shortcut_order, public.invoice, public.invoice_discount, public.invoice_transaction, public.product_finish, public.reservation, public.reservation_discount, public.business_customer, public.reservation_order, public.product_finish_movement, public.reservation_transaction, public.expenditure, public.add_take_money, public.customer_order_tracking, public.order_status, public.log TO authenticated;
GRANT SELECT (id, id_business, username, is_admin, is_active, is_deleted, theme_id, color_mode, created_at)
  ON public.staff TO authenticated;

-- "May be hard-deleted" list (SOFT-DELETE RULE), each only in its case, checked by its function.
GRANT DELETE ON public.reservation_discount, public.product_img, public.currency, public.product_finish,
  public.shortcut_order, public.menu_printer TO fasolya_api;
