# Restaurant (`apps/staff/business-types/restaurant.ts`)

The only place that decides what a restaurant sees in the staff app (CLAUDE.md section 1, Business types): its home
page and its menu of pages. A page joins the menu here when it is built; the planned ones are in docs/INDEX.md.

- Home page: `/dashboard/`, today as cards (owner's decision, 2026-11-27); the Floor is one tap away, second in the menu.
- Menu: Dashboard, Floor, Kitchen, Online orders, Bookings, Menu, Customers, Corrections, Suppliers, Inventory, Expenses, Staff, Reports, Change history, Printers, Settings (more join as they are built). The Bill opens from the Floor.
- `business-types/nav.ts` builds the side menu from it for every page, marking the open one. While the design is
  reviewed, the Design and Motion previews are added at the end (a `shortcut:` comment; removed before launch).
