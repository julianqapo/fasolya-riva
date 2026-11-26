// apps/staff/app/auth-gate.paths.ts — the only addresses a device that is not signed in may see (auth-gate.tsx). Its own
// file so it can be tested without the browser.

const OPEN = ["/login"];

/** True for the login page only; every other address (previews, a mistyped address) needs a login. */
export const isOpenPage = (path: string) => OPEN.some((p) => path === p || path.startsWith(`${p}/`));
