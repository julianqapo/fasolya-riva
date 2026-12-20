# Shop PCs (`apps/admin/app/shop-pcs/`)

**For:** seeing a silent or stuck shop PC, or an old version, before its owner calls. Reads only.

- **All / Problem / Waiting** (`pc-show`), with the counts of problems and waiting PCs; **Search**.
- The table is `admin_list_shop_pcs`: the business, how it is (the same check as the owner's Shop PC card,
  `fn_shop_pc_health`: out of touch, sync stuck, move refused; else waiting for approval, no shop PC, not watched, or fine), the
  version, when it last reached the cloud, changes not sent, errors in 24 hours. Sorted by any heading but health, silent
  longest first at the start, 20 at a time, read again every minute.
- **Not watched (cloud)**: a cloud-mode business's shop PC (owner, 2026-12-20). Only a hybrid business's PC reports to the
  cloud, so nothing tells whether a cloud business's PC is on. Why not "Fine": it would be a guess. Example: Adam Grill
  (`business.sync_type` cloud) unplugs the PC that prints its kitchen tickets on Saturday; "Fine" would still show.
