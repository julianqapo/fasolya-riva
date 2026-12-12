// apps/customer/business-types/restaurant.ts — what a customer sees at a restaurant (CLAUDE.md, Business types: the
// only place that decides it; never `if (type === …)` in a page). A restaurant's own page is its menu; a customer
// orders at their table (seated by the table's QR code), as takeaway, or delivered; seated, they also get the table's
// bill, gifts and chat (GIFT WISH RULE, CUSTOMER CHAT RULE: restaurants only).
export const restaurant = {
  type: "restaurant",
  /** The order kinds offered, in this order (checkout_order's p_order_type). */
  orderTypes: ["on_site", "takeaway", "delivery"] as const,
  /** Seated at a table: the table page with its four tabs. */
  table: true,
  /** What search engines are told it is (schema.org's word), and that its own page is its menu ([slug].preview.ts). */
  schema: { type: "Restaurant", menu: true },
} as const;
