// apps/staff/app/design/motion/motion.logic.ts — the motion page's state: a pretend bill whose lines can be added,
// removed, sorted and moved through their statuses; the total; a pretend reload; and a message. Nothing is saved:
// it only drives the animations (ui-instructions.txt deliverable 6). No JSX.
"use client";
import { useCallback, useMemo, useRef, useState } from "react";
import { useToast } from "@fasolya/ui/components/Toast";

export type Status = "new" | "waiting" | "done";
export type Line = { id: number; item: string; qty: number; price: number; status: Status; fresh: boolean; index: number };

const MENU = [["kebab", 14000], ["falafel", 4000], ["hummus", 5000], ["fattoush", 6000], ["baklava", 7000], ["ayran", 1500],
  ["coffee", 3000], ["water", 500], ["grilled_chicken", 15000], ["lemon_mint", 3000], ["burger", 12000], ["tea", 1500]] as const;
const NEXT: Record<Status, Status> = { new: "waiting", waiting: "done", done: "new" };

const start = (): Line[] => MENU.slice(8).map(([item, price], i) =>
  ({ id: i + 1, item, price, qty: 1 + (i % 3), status: (["done", "waiting", "new", "new"] as const)[i], fresh: false, index: 0 }));

export function useMotionDemo(t: (key: string) => string) {
  const toast = useToast();
  const [lines, setLines] = useState<Line[]>(start);
  const nextId = useRef(100);
  const [loading, setLoading] = useState(false);

  const make = (index: number): Line => {
    const [item, price] = MENU[nextId.current % MENU.length];
    return { id: ++nextId.current, item, price, qty: 1, status: "new", fresh: true, index };
  };
  const add = useCallback(() => setLines((all) => [...all, make(0)]), []);
  // 8 rows at once: they come in one after another, 20ms apart
  const addMany = useCallback(() => setLines((all) => [...all, ...Array.from({ length: 8 }, (_, i) => make(i))]), []);
  const remove = useCallback((id: number) => setLines((all) => all.filter((l) => l.id !== id)), []);
  const sort = useCallback(() => setLines((all) => {
    const up = [...all].sort((a, b) => a.price * a.qty - b.price * b.qty);
    // a second tap sorts the other way, so the rows always move
    return up.every((l, i) => l.id === all[i].id) ? up.reverse() : up;
  }), []);
  const nextStatus = useCallback((id: number) => setLines((all) => all.map((l) => l.id === id ? { ...l, status: NEXT[l.status] } : l)), []);
  const total = useMemo(() => lines.reduce((sum, l) => sum + l.price * l.qty, 0), [lines]);

  const reload = useCallback(() => { setLoading(true); setTimeout(() => setLoading(false), 1400); }, []);
  const showMessage = useCallback(() => toast(t("toast.text")), [toast, t]);

  return { lines, total, add, addMany, remove, sort, nextStatus, loading, reload, showMessage };
}
export type MotionState = ReturnType<typeof useMotionDemo>;
