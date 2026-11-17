# Documentation index

The map of both apps. Every page, sub page, shared component, service, table, RPC and trigger is
listed here with one line and a link. Rules: see [CLAUDE.md](../CLAUDE.md) section 2.

`docs/` mirrors `apps/` folder for folder, route groups included:
`apps/<app>/app/(<group>)/<page>/<subpage>/` → `docs/<app>/(<group>)/<page>/<subpage>/README.md`.
Groups: `(shared)` for every business type, or `(restaurant)`, `(hotel)`, `(clinic)`, `(retailer)`.

## Staff app pages (`apps/staff/`)

_None yet._ Add one line per page, under its group:
`- [Page name](staff/(<group>)/<page>/README.md) — what it is for`

## Customer app pages (`apps/customer/`)

_None yet._ Add one line per page, under its group:
`- [Page name](customer/[slug]/(<group>)/<page>/README.md) — what it is for`

## Business types

_None yet._ One line per type file in each app:
`- [restaurant](staff/business-types/restaurant.md) — its menu, home page, and which shared pages it shows`

## Shared components (`shared/ui/`)

_None yet._ Add one line per component: `- [Name](shared/ui/<component>.md) — what it does`

## Services (`shared/services/`)

_None yet._ Add one line per service interface: `- [Name](shared/services/<service>.md) — what it does, which implementations exist`

## Database

See [sql/INDEX.md](../sql/INDEX.md) for every table, RPC and trigger function.
