// shared/ui/record.ts — the one way every page reads what belongs to ONE record (a customer's debts, a bill's detail, a
// product's batches, a supplier's invoices): useRecord(key, read). Each answer is kept together with the key it was read for,
// and the page gets it only while that key is still the one on screen; any other key shows "loading". So a reply that comes
// late can never be drawn under another record (owner, 2026-12-09: "everything should belong to the same record").
// Why: each page kept its own "latest answer" and drew it under whatever was picked now. Example: a waiter taps Sara, then
// Ali; Sara's slower reply lands last and Ali's column lists Sara's bills, and Pay debt mixes the two.
// Checked by shared/ui/record.test.ts (the rule) and its guard over every page's logic.
import { useCallback, useEffect, useRef, useState } from "react";

/** An answer and the record it belongs to. */
export type Answer<K, A> = { key: K; data: A | null; error: unknown };

/** Pure: the answer, only if it was read for this key (else null: not read yet for the record on screen). */
export const ownAnswer = <K, A>(answer: Answer<K, A> | null, key: K | null): Answer<K, A> | null =>
  answer !== null && key !== null && answer.key === key ? answer : null;

/** Pure: what a failed read leaves in state. A quiet reload keeps already-loaded data for the SAME key; if no data for
 *  this key is on screen yet (e.g. a quiet reload superseded an in-flight initial read or retry), surface the error so the
 *  pane never stays stuck in `loading: true` forever. */
export const errorAnswer = <K, A>(prev: Answer<K, A> | null, key: K, error: unknown, quiet: boolean): Answer<K, A> =>
  quiet && prev !== null && prev.key === key && prev.data !== null ? prev : { key, data: null, error };

/**
 * Reads what belongs to the record `key` (null: none picked) whenever the key changes, and gives it back only for that key.
 * `reload()` reads the same record again quietly: what is on screen stays until the new answer comes, and a failed quiet
 * read keeps already-loaded data for this key (if no data is on screen yet, the error is shown so loading never wedges); it
 * resolves to that failure (null when the read came), so a part that asked for its next 50 can say why they did not come.
 * Only the newest request may answer, so an older reply of the same record never overwrites a newer one.
 */
export function useRecord<K extends string | number, A>(key: K | null, read: (key: K) => Promise<A>) {
  const [answer, setAnswer] = useState<Answer<K, A> | null>(null);
  const asked = useRef(0);
  const readNow = useRef(read);
  readNow.current = read;
  const keyNow = useRef(key);
  keyNow.current = key;

  const ask = useCallback(async (k: K | null, quiet: boolean): Promise<unknown> => {
    const n = ++asked.current;
    if (k === null) { setAnswer(null); return null; }
    try {
      const data = await readNow.current(k);
      if (n === asked.current) setAnswer({ key: k, data, error: null });
      return null;
    } catch (error) {
      if (n === asked.current) setAnswer((prev) => errorAnswer(prev, k, error, quiet));
      return error;
    }
  }, []);
  useEffect(() => { void ask(key, false); }, [key, ask]);
  /** The record on screen read again; its old answer stays until the new one comes. Resolves to its failure, else null. */
  const reload = useCallback(() => ask(keyNow.current, true), [ask]);
  /** The record on screen read again from nothing (Try again after a failure). */
  const retry = useCallback(() => { setAnswer(null); return ask(keyNow.current, false); }, [ask]);

  const mine = ownAnswer(answer, key);
  return { data: mine?.data ?? null, error: mine?.error ?? null, loading: key !== null && mine === null, reload, retry };
}
