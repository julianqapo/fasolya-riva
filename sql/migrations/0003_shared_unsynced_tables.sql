-- 0003_shared_unsynced_tables
--
-- RUNS ON: both
-- WHAT:    Creates the tables of group 2 (BOTH, NOT SYNCED, WHERE EACH TABLE EXISTS) except
--          schema_migration, which 0001 created: business_type and access_list with their fixed
--          seeds, business, business_sync, system_error_log, daily_job_run, request_key. Turns on
--          RLS on each (policies come in a later migration; until then no login reads them).
-- WHY:     Every other table points to business, so it comes first. These tables are on both
--          servers but never synced: each server keeps its own copy.
-- MATCHES: sql/tables/business_type.sql, access_list.sql, business.sql, business_sync.sql,
--          system_error_log.sql, daily_job_run.sql, request_key.sql

-- business_type (sql/tables/business_type.sql)
CREATE TABLE public.business_type (
  id   bigint      NOT NULL,
  name varchar(50) NOT NULL,
  CONSTRAINT business_type_pkey PRIMARY KEY (id),
  CONSTRAINT business_type_name_key UNIQUE (name)
);

INSERT INTO public.business_type (id, name) VALUES
  (1, 'restaurant'), (2, 'hotel'), (3, 'retailer'), (4, 'clinic');

-- access_list (sql/tables/access_list.sql)
CREATE TABLE public.access_list (
  id   bigint      NOT NULL,
  code varchar(50) NOT NULL,
  name jsonb       NOT NULL,
  CONSTRAINT access_list_pkey PRIMARY KEY (id),
  CONSTRAINT access_list_code_key UNIQUE (code),
  CONSTRAINT access_list_name_languages_check CHECK (name ?& ARRAY['en', 'ar', 'syr', 'ku'])
);

INSERT INTO public.access_list (id, code, name) VALUES
  ( 1, 'take_orders',             '{"en":"Take orders","ar":"أخذ الطلبات","syr":"ܫܩܠܬܐ ܕܛܠܒ̈ܬܐ","ku":"وەرگرتنی داواکاری"}'),
  ( 2, 'cancel_order_line',       '{"en":"Cancel order items","ar":"إلغاء عناصر الطلب","syr":"ܒܛܠܬܐ ܕܛܠܒ̈ܬܐ","ku":"هەڵوەشاندنەوەی داواکاری"}'),
  ( 3, 'take_payment',            '{"en":"Take payments","ar":"استلام المدفوعات","syr":"ܩܒܠܬܐ ܕܦܘܪ̈ܥܢܐ","ku":"وەرگرتنی پارە"}'),
  ( 4, 'cancel_payment',          '{"en":"Cancel payments","ar":"إلغاء المدفوعات","syr":"ܒܛܠܬܐ ܕܦܘܪ̈ܥܢܐ","ku":"هەڵوەشاندنەوەی پارەدان"}'),
  ( 5, 'give_discount',           '{"en":"Give discounts","ar":"منح الخصومات","syr":"ܝܗܒܬܐ ܕܒܨܪܘܢܐ","ku":"داشکاندن"}'),
  ( 6, 'write_off_bill',          '{"en":"Write off a bill","ar":"شطب الفاتورة","syr":"ܫܒܩܬܐ ܕܚܘܫܒܢܐ","ku":"لابردنی پسوولە"}'),
  ( 7, 'corrections',             '{"en":"Corrections and refunds","ar":"التصحيحات والاسترجاع","syr":"ܬܘܪ̈ܨܐ ܘܦܢܝ̈ܬܐ","ku":"ڕاستکردنەوە و گەڕاندنەوەی پارە"}'),
  ( 8, 'online_orders',           '{"en":"Online orders","ar":"الطلبات عبر الإنترنت","syr":"ܛܠܒ̈ܬܐ ܡܢ ܐܦܠܝܩܐܝܫܢ","ku":"داواکاری ئۆنلاین"}'),
  ( 9, 'grant_permissions',       '{"en":"Give permissions","ar":"منح الصلاحيات","syr":"ܝܗܒܬܐ ܕܐܘ̈ܡܢܘܬܐ","ku":"پێدانی دەسەڵات"}'),
  (10, 'receive_stock',           '{"en":"Receive stock","ar":"استلام المخزون","syr":"ܩܒܠܬܐ ܕܐܘܨܪܐ","ku":"وەرگرتنی کاڵا"}'),
  (11, 'stock_loss',              '{"en":"Stock losses","ar":"خسائر المخزون","syr":"ܚܘܣܪ̈ܢܐ ܕܐܘܨܪܐ","ku":"زیانی کاڵا"}'),
  (12, 'pay_suppliers',           '{"en":"Pay suppliers","ar":"الدفع للموردين","syr":"ܦܘܪܥܢܐ ܠܡܛܝܒ̈ܢܐ","ku":"پارەدان بە دابینکەر"}'),
  (13, 'cancel_supplier_payment', '{"en":"Cancel supplier payments","ar":"إلغاء دفعات الموردين","syr":"ܒܛܠܬܐ ܕܦܘܪܥܢܐ ܠܡܛܝܒ̈ܢܐ","ku":"هەڵوەشاندنەوەی پارەدانی دابینکەر"}'),
  (14, 'expenses',                '{"en":"Expenses","ar":"المصاريف","syr":"ܢܦܩ̈ܬܐ","ku":"خەرجی"}'),
  (15, 'cancel_expense',          '{"en":"Cancel expenses","ar":"إلغاء المصاريف","syr":"ܒܛܠܬܐ ܕܢܦܩ̈ܬܐ","ku":"هەڵوەشاندنەوەی خەرجی"}'),
  (16, 'cash_drawer',             '{"en":"Cash in and out","ar":"إدخال وإخراج النقد","syr":"ܡܥܠܬܐ ܘܡܦܩܬܐ ܕܟܣܦܐ","ku":"دانان و هەڵگرتنی پارە"}'),
  (17, 'cancel_cash_drawer',      '{"en":"Cancel cash in and out","ar":"إلغاء إدخال وإخراج النقد","syr":"ܒܛܠܬܐ ܕܡܥܠܬܐ ܘܡܦܩܬܐ ܕܟܣܦܐ","ku":"هەڵوەشاندنەوەی دانان و هەڵگرتنی پارە"}'),
  (18, 'manage_menu',             '{"en":"Manage the menu","ar":"إدارة القائمة","syr":"ܡܕܒܪܢܘܬܐ ܕܡܢܝܘ","ku":"بەڕێوەبردنی لیست"}'),
  (19, 'manage_places',           '{"en":"Manage tables and rooms","ar":"إدارة الطاولات والغرف","syr":"ܡܕܒܪܢܘܬܐ ܕܦ̈ܬܘܪܐ ܘܐܬܪ̈ܘܬܐ","ku":"بەڕێوەبردنی مێز و ژوور"}'),
  (20, 'manage_customers',        '{"en":"Manage customers","ar":"إدارة الزبائن","syr":"ܡܕܒܪܢܘܬܐ ܕܙܒ̈ܘܢܐ","ku":"بەڕێوەبردنی کڕیاران"}'),
  (21, 'manage_printers',         '{"en":"Manage printers","ar":"إدارة الطابعات","syr":"ܡܕܒܪܢܘܬܐ ܕܛܒ̈ܥܐ","ku":"بەڕێوەبردنی چاپکەر"}'),
  (22, 'view_reports',            '{"en":"View reports","ar":"عرض التقارير","syr":"ܚܙܝܬܐ ܕܡܘܕܥ̈ܢܘܬܐ","ku":"بینینی ڕاپۆرت"}');

-- business (sql/tables/business.sql)
CREATE TABLE public.business (
  id                bigserial    NOT NULL,
  organization_slug varchar(40)  NOT NULL,
  email             varchar(320) NOT NULL,
  name              varchar(200) NOT NULL,
  id_business_type  bigint       NOT NULL,
  sync_type         public.sync_type NOT NULL DEFAULT 'hybrid',
  timezone          varchar(64)  NOT NULL,
  closed_at         timestamptz  NULL,
  created_at        timestamptz  NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT business_pkey PRIMARY KEY (id),
  CONSTRAINT business_organization_slug_key UNIQUE (organization_slug),
  CONSTRAINT business_email_key UNIQUE (email),
  -- a fixed list never deleted, and a business is never deleted either
  CONSTRAINT business_id_business_type_fkey FOREIGN KEY (id_business_type)
    REFERENCES public.business_type (id) ON DELETE RESTRICT,
  CONSTRAINT business_slug_format_check
    CHECK (organization_slug ~ '^[a-z][a-z0-9-]{1,38}[a-z0-9]$'),
  CONSTRAINT business_slug_reserved_check
    CHECK (organization_slug NOT IN ('login', 'logout', 'signup', 'account', 'orders',
                                     'settings', 'help', 'offline')),
  CONSTRAINT business_id_lock_range_check CHECK (id < 2147483647)
);

-- business_sync (sql/tables/business_sync.sql)
CREATE TABLE public.business_sync (
  id_business                   bigint      NOT NULL,
  switch_requested_to           varchar(10) NULL,
  is_lockdown_mode              boolean     NOT NULL DEFAULT false,
  lockdown_started_at           timestamptz NULL,
  lockdown_pending_at_start     integer     NULL,
  lockdown_last_progress_at     timestamptz NULL,
  lockdown_last_progress_count  integer     NULL,
  consecutive_failed_lockdowns  integer     NOT NULL DEFAULT 0,
  last_lockdown_failure_at      timestamptz NULL,
  last_lockdown_failure_pending integer     NULL,
  is_log_download_done          boolean     NOT NULL DEFAULT true,
  id_local_server               uuid        NULL,
  is_replaced                   boolean     NOT NULL DEFAULT false,
  created_at                    timestamptz NOT NULL DEFAULT pg_catalog.now(),
  updated_at                    timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT business_sync_pkey PRIMARY KEY (id_business),
  CONSTRAINT business_sync_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE CASCADE,
  CONSTRAINT business_sync_switch_check CHECK (switch_requested_to IN ('cloud', 'hybrid')),
  CONSTRAINT business_sync_counts_check CHECK (
    consecutive_failed_lockdowns >= 0
    AND (lockdown_pending_at_start IS NULL OR lockdown_pending_at_start >= 0)
    AND (lockdown_last_progress_count IS NULL OR lockdown_last_progress_count >= 0)
    AND (last_lockdown_failure_pending IS NULL OR last_lockdown_failure_pending >= 0))
);

-- system_error_log (sql/tables/system_error_log.sql)
CREATE TABLE public.system_error_log (
  origin        varchar(5)   NOT NULL,
  id_business   bigint       NOT NULL,
  id            bigserial    NOT NULL,
  table_name    varchar(60)  NULL,
  record_id     bigint       NULL,
  id_staff      bigint       NULL,
  id_customer   uuid         NULL,
  error_source  public.error_source   NOT NULL,
  error_code    varchar(50)  NOT NULL,
  error_message text         NOT NULL,
  error_details jsonb        NOT NULL DEFAULT '{}'::jsonb,
  severity      public.error_severity NOT NULL,
  is_resolved   boolean      NOT NULL DEFAULT false,
  created_at    timestamptz  NOT NULL DEFAULT pg_catalog.now(),
  is_synced     boolean      NOT NULL DEFAULT false,
  counter       bigint       NOT NULL,
  CONSTRAINT system_error_log_pkey PRIMARY KEY (origin, id_business, id),
  CONSTRAINT system_error_log_counter_key UNIQUE (origin, id_business, counter),
  CONSTRAINT system_error_log_origin_check CHECK (origin IN ('local', 'cloud')),
  CONSTRAINT system_error_log_business_check CHECK (id_business >= 0),
  CONSTRAINT system_error_log_counter_check CHECK (counter > 0),
  CONSTRAINT system_error_log_one_actor_check CHECK (id_staff IS NULL OR id_customer IS NULL)
);

CREATE INDEX system_error_log_push_idx
  ON public.system_error_log (id_business, counter) WHERE origin = 'local' AND NOT is_synced;

-- daily_job_run (sql/tables/daily_job_run.sql)
CREATE TABLE public.daily_job_run (
  id_business bigint      NOT NULL,
  last_day    date        NOT NULL,
  updated_at  timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT daily_job_run_pkey PRIMARY KEY (id_business),
  -- a business is never deleted, so its job row never loses its parent
  CONSTRAINT daily_job_run_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT
);

-- request_key (sql/tables/request_key.sql)
CREATE TABLE public.request_key (
  id            bigserial   NOT NULL,
  id_business   bigint      NOT NULL,
  request_key   uuid        NOT NULL,
  function_name varchar(60) NOT NULL,
  inputs_hash   text        NOT NULL,
  result        jsonb       NULL,
  created_at    timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT request_key_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT request_key_key UNIQUE (id_business, request_key),
  -- a business is never deleted
  CONSTRAINT request_key_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT
);

CREATE INDEX request_key_created_at_idx ON public.request_key (created_at);

-- RLS on every table (design notes, RLS section). No policy yet: nothing is readable by a login.
ALTER TABLE public.business_type    ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.access_list      ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.business         ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.business_sync    ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.system_error_log ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.daily_job_run    ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.request_key      ENABLE ROW LEVEL SECURITY;

-- Logins may read the two fixed lists and (through RLS) their own business.
GRANT SELECT ON public.business_type, public.access_list, public.business TO authenticated;

-- "May be hard-deleted" list (SOFT-DELETE RULE): request_key rows older than 2 days.
GRANT DELETE ON public.request_key TO fasolya_api;
