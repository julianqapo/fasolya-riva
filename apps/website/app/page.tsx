// apps/website/app/page.tsx — fasolya.com itself. Restaurants are the only business type today (CLAUDE.md section 2,
// Build order: restaurant first), so the home page is the restaurant page; once hotels, retailers or clinics are built,
// this becomes the page that lets a visitor pick their type, and each keeps its own page (/restaurant/, /hotel/, …).
export { default } from "./restaurant/page.tsx";
