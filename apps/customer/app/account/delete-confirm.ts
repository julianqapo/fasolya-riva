// apps/customer/app/account/delete-confirm.ts — when Delete my account may be pressed (owner, 2026-12-08): the customer typed
// their own email and ticked "I understand". Case and spaces around it do not count. Why: one tap on Delete erased the account.
// A screen check only: the email is on the profile card for anyone signed in, so the database checking it would protect nothing.

/** The typed email is the account's own: same letters, any case, spaces around it ignored. */
export const emailMatches = (typed: string, email: string | null | undefined) =>
  !!email && typed.trim().toLowerCase() === email.trim().toLowerCase();

/** Delete works only with the right email and the box ticked. */
export const canDelete = (typed: string, email: string | null | undefined, sure: boolean) => sure && emailMatches(typed, email);
