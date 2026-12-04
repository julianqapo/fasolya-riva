// apps/customer/app/[slug]/(restaurant)/table/table.address.ts — the table page's open tab and chat are its address (?tab=chat&chat=5)
// and nothing else, and a message that did not go out comes back into the box. Plain TypeScript, tested in table.test.ts.
// Why the address: the bell's "Open chat" goes to this page's address, and a customer already on the page saw nothing happen,
// because the tab was read from the address only when the page first opened.
export const TABS = ["menu", "bill", "gifts", "chat"] as const;
export type Tab = (typeof TABS)[number];

/** The tab and chat an address asks for; a tab nobody knows is the menu, and a chat is open only on its own tab. */
export function readAddress(params: { get(name: string): string | null }): { tab: Tab; chat: number | null } {
  const tab = TABS.find((x) => x === params.get("tab")) ?? "menu", chat = Number(params.get("chat"));
  return { tab, chat: tab === "chat" && Number.isSafeInteger(chat) && chat > 0 ? chat : null };
}
export const addressOf = (tab: Tab, chat: number | null = null) => `?tab=${tab}${tab === "chat" && chat ? `&chat=${chat}` : ""}`;

/** A message that failed to send goes back into its box, before anything typed since. */
export const putBack = (failed: string, typed: string | undefined) => (typed?.trim() ? `${failed} ${typed}` : failed);
