# Customer services (`shared/services/customer.ts`)

Every outside dependency of the customer app as one interface (CLAUDE.md section 5). The app picks the
implementation in `apps/customer/services.container.ts`; logic hooks get it with `useCustomerServices()`
(`customer-services.tsx`, its own provider: a customer login has none of the staff services).

| Service | Calls | Notes |
|---|---|---|
| `auth` | Supabase Auth email code (`supabase/email-code.ts`, shared with the staff app's owner login), `get_my_profile`, `register_customer` | `current()` gives the email and the account (null until the name step). |
| `profile` | `update_my_profile` | Name, nickname, theme, light/dark: the theme follows the customer to any device. |
| `places` | `search_businesses`, `add_favourite_business`, `remove_favourite_business` | 30 a page; pinned first. |

**Reads** go straight to the database as the customer's own login. **Writes** go through the customer cloud API
(`customerApi`, `cloud/functions/customer-api`), which runs them as the same login and logs a failure for the
developer (WHO LOGS A FAILED ACTION). Every call gives up after 10 seconds (TIMEOUT) and fails with the database's own
code. Implementations: `supabase/customer.ts`; pretend one for the tests: `mock/customer.ts`.
