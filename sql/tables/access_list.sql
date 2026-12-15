-- access_list:
-- -id
-- -code
-- -name
--
-- EXISTS ON:     both, not synced
-- PURPOSE:       The fixed list of permissions the owner can give to staff, shared by every
--                business. The owner (staff.is_admin = true) holds every permission without a row;
--                every other staff member holds only the ones switched on for them in
--                access_permission. There is no manager role (owner's decision 2026-11-21).
-- USED BY:       the staff page that sets permissions (set_staff_permission); fn_staff_login and fn_has_permission
--                in every staff function.
-- RELATIONSHIPS: access_list.id → access_permission.id_access_list (one-to-many)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id    (bigint) fixed number per permission, the same on every server
--   -code (varchar(50), NOT NULL, UNIQUE. The fixed name the permission check uses, e.g.
--          'write_off_bill'. The full list is the seed in sql/tables/access_list.sql.)
--     Why a code: the check must not depend on a translated name, and an id can differ
--     between servers.
--   -name #json type, because it will contain multiple languages {en, ar, syr, ku}
--     Every multi-language name field (access_list, Menu, Product, product_prep, ...) uses
--     exactly these four keys, the same codes as the app's translation files (CLAUDE.md:
--     English en, Arabic ar, Syriac syr, Kurdish Sorani ku). Why: an older version used
--     {ar, en, kr}, which had no Syriac and a Kurdish code the app does not use, so those
--     names would show blank in two languages.
--     Type: jsonb.
-- TRIGGERS:      none
-- FUNCTIONS:     rpc/fn_staff_login.sql and rpc/fn_has_permission.sql (read code), set_staff_permission (reads id)
-- RULES:
--   Seeded by migration with FIXED ids, never by the app. Why fixed: access_permission is synced
--     and points to these ids; if a server had numbered the list differently, a permission given
--     as "take_payment" on one server would mean another permission on the other.
--   CHECK name has the four language keys. Why: a missing key shows a blank name in that language.
--   Permissions and what each allows (each function's sql/rpc/ file says which one it needs):
--     take_orders        open a bill, add order lines, bookings
--     cancel_order_line  cancel a line (put back or wasted)
--     take_payment       payments, debt payments, tips, close a bill
--     cancel_payment     cancel a bill's payment (cancel_transaction)
--     give_discount      retired (0262): a bill's discount is 'corrections' now; the row stays (ONE WRITE-OFF PERMISSION RULE)
--     write_off_bill     retired (0261): no function checks it and the staff page does not show it; the row stays,
--                        since access_permission rows point to it (ONE WRITE-OFF PERMISSION RULE)
--     corrections        discounts, write-offs, corrections and refunds: set or remove a bill's discount (0262),
--                        close a bill with a write-off (WRITE-OFF PERMISSION RULE), correct_transaction, return_items, refund_bill, write_off_debt (one permission, owner 2026-12-09)
--     online_orders      approve or reject app orders, order status, cancel an online order
--     grant_permissions  give or take away permissions the caller holds (GRANT LIMIT RULE)
--     receive_stock      supplier invoices, receive stock, correct a batch
--     stock_loss         damage, write-off, consumption, return to supplier, cancel a movement
--     pay_suppliers      supplier invoice payments
--     cancel_supplier_payment  cancel a supplier invoice payment
--     expenses           record an expense
--     cancel_expense     cancel an expense
--     cash_drawer        money in or out of the drawer, tip payout
--     cancel_cash_drawer cancel a money in / out row
--     manage_menu        products, prices, menu sections, photos, prep cost, shortcut notes
--     manage_places      tables, rooms and other places
--     manage_customers   the business's own customer list (business_customer)
--     manage_printers    which printer prints which menu section
--     view_reports       reports and dashboards
--     advanced_reports   Insights: the stock forecast, waste, profit by item, busy hours and supplier prices (ADVANCED
--                        REPORTS RULE, 0346; owner, 2026-12-15). Its own permission, not view_reports: the owner
--                        chooses who sees what the business earns on each item and what each supplier charges.
--   Owner only, never a permission: add, suspend or remove staff; currencies and exchange rates;
--     closing the business; approving a local server; switching modes.
--   The syr and ku names below are first drafts and must be checked by a native speaker.
--   access_list:   (DEFINED IN sql/tables/access_list.sql, with the full permission list)
--   PRIMARY KEY (id)
--
--   create a function that will check permission if the user staff have the right permission, it will return true, and allow the action, otherwise, raise an error to block that action.
--   the function will take one input (section_trying_to_access), and it will search in (access_permission) to find out if the user has that permision or not. Missing permission → DETAIL code NO_PERMISSION, nothing saved.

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
  ( 7, 'corrections',             '{"en":"Discounts, write-offs, corrections and refunds","ar":"الخصومات والشطب والتصحيحات والاسترجاع","syr":"ܒܨܪܘ̈ܢܐ، ܫܒܩܬ̈ܐ، ܬܘܪ̈ܨܐ ܘܦܢܝ̈ܬܐ","ku":"داشکاندن، لابردن، ڕاستکردنەوە و گەڕاندنەوەی پارە"}'),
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
  (22, 'view_reports',            '{"en":"View reports","ar":"عرض التقارير","syr":"ܚܙܝܬܐ ܕܡܘܕܥ̈ܢܘܬܐ","ku":"بینینی ڕاپۆرت"}'),
  (23, 'advanced_reports',        '{"en":"Advanced reports","ar":"التقارير المتقدمة","syr":"ܡܘܕܥ̈ܢܘܬܐ ܡܬܩܕܡ̈ܬܐ","ku":"ڕاپۆرتی پێشکەوتوو"}');   -- 0355
