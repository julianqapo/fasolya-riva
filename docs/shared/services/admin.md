# Admin (`shared/services/admin.ts`, `shared/services/supabase/admin.ts`)

The admin app's services (`apps/admin/`): `AdminAuth` (the email code, `admin_sign_in`, a fresh code for a change) and
`AdminDb` (one method per `admin_*` function), with `push` from `supabase/push.ts` (app `"admin"`). One implementation,
the cloud's: the admin tables exist only there. The client keeps its login under its own storage key (`fasolya-admin`), so
an owner logged in to the staff app in the same browser is never taken for an admin.
- `current()` and `verifyCode()` call `admin_sign_in`; NO_PERMISSION or EMAIL_LOGIN_NEEDED logs the device out.
- `sendFreshCode()` / `verifyFreshCode()` renew the code on the same client, so the next change passes `fn_admin_login`'s
  10-minute check; with no email on the login they answer LOGIN_AGAIN.
- Tests: `supabase/admin.int.test.ts`, tested on real rows on `fasolya_dev_cloud` (`dev-cloud.int.ts`; runs when `FASOLYA_DEV_CLOUD_URL` is set). The database side of every admin function is tested in `sql_test/attack/117..125`.
