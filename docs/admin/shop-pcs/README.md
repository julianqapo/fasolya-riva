# Shop PCs (`apps/admin/app/shop-pcs/`)

**For:** seeing a silent or stuck shop PC, or an old version, before its owner calls. Reads only.

- **All / Problem / Waiting** (`pc-show`), with the counts of problems and waiting PCs; **Search**.
- The table is `admin_list_shop_pcs`: the business, how it is (the same check as the owner's Shop PC card,
  `fn_shop_pc_health`: out of touch, sync stuck, move refused; else waiting for approval, no shop PC, or fine), the
  version, when it last reached the cloud, changes not sent, errors in 24 hours. Sorted by any heading but health, silent
  longest first at the start, 50 at a time, read again every minute.
