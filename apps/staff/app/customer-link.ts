// apps/staff/app/customer-link.ts — the customer app's addresses the staff app hands out: the business's own page,
// go.fasolya.com/<organization_slug> (Settings' Copy link, the Menu page's QR code), and a table's join link (the Bill
// page's QR code). One place, so they always point at the same customer app: go.fasolya.com, or the development one from
// the environment (NEXT_PUBLIC_CUSTOMER_URL). Why: Settings copied go.fasolya.com while the Bill used the environment's
// address, so in development the two led to different apps.

export const CUSTOMER_URL = (process.env.NEXT_PUBLIC_CUSTOMER_URL || "https://go.fasolya.com").replace(/\/+$/, "");

/** The business's own page: its menu, open to anyone, signed in or not (sql/RULES.md: LOOK BEFORE SIGNING IN). */
export const placeLink = (slug: string) => `${CUSTOMER_URL}/${slug}`;

/** A table's join link: the customer joins that open bill (sql/tables/join_table.sql, HOW A CUSTOMER JOINS A BILL). */
export const joinLink = (slug: string, idBill: number, token: string) => `${CUSTOMER_URL}/${slug}/join/${idBill}/${token}`;
