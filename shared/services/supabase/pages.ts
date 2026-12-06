// shared/services/supabase/pages.ts — a long table read, 100 rows at a time. One shop PC answer holds at most this many
// (shop-pc/server/src/tablets/rest.ts READ_CAP). A read with no limit is refused once the table has more, so every list that
// can grow asks for the next 100 until it has what it needs. The screen still shows the whole list.
export const PAGE = 100;

/** Every row `read` returns, from `from` 0, 100, 200, … until a short page, or `stopAt` rows, whichever comes first. */
export async function allPages<T>(read: (from: number) => Promise<T[] | null>, stopAt = Number.POSITIVE_INFINITY): Promise<T[]> {
  const out: T[] = [];
  for (let from = 0; out.length < stopAt; from += PAGE) {
    const got = (await read(from)) ?? [];
    out.push(...got.slice(0, stopAt - out.length));
    if (got.length < PAGE) break;
  }
  return out;
}
