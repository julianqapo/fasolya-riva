// apps/customer/app/[slug]/[slug].visitor.ts — what a tap on Add does on a place's page, for whoever taps it (owner,
// 2026-12-11): a signed-in customer adds the dish to their order; a visitor without an account gets "Sign in to order" and
// nothing goes in a basket (sql/RULES.md: LOOK BEFORE SIGNING IN: looking needs no account, ordering does); while the
// sign-in is still being read (or could not be), nobody is taken for a visitor: the page says it is loading, or why not.
// Used by [slug].logic.ts; tested in [slug].visitor.test.ts.

export type AddAnswer = "add" | "ask_sign_in" | "wait";

export const addAnswer = (signedIn: boolean, sessionRead: boolean): AddAnswer =>
  signedIn ? "add" : sessionRead ? "ask_sign_in" : "wait";
