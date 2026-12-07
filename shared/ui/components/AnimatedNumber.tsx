"use client";
// shared/ui/components/AnimatedNumber.tsx — a number that counts to its new value in 300ms (totals, counters;
// ui-instructions.txt section 6, Numbers and totals), in tabular digits so it never jiggles. With reduced motion it
// changes at once. The page formats it (formatMoney, formatNumber), so the currency is always shown.
import { useEffect, useRef, useState } from "react";
import { animate } from "motion/react";
import { easing } from "../motion.ts";
import { useReduceMotion } from "../reduce-motion.tsx";

export function AnimatedNumber({ value, format }: { value: number; format: (n: number) => string }) {
  const reduce = useReduceMotion();
  const [shown, setShown] = useState(value);
  const current = useRef(value);
  useEffect(() => {
    if (reduce) { current.current = value; setShown(value); return; }
    // starts from wherever the last count stopped, so a second change mid-count never jumps back
    const run = animate(current.current, value, { duration: 0.3, ease: easing.out,
      onUpdate: (v) => { current.current = v; setShown(v); } });
    return () => run.stop();
  }, [value, reduce]);
  // while counting, only as many decimals as the new value has: 10,000 → 15,000 IQD counts in whole dinars, $10.25 keeps
  // its cents (MONEY IS A NUMBER RULE: an amount has up to 3 decimals)
  const step = 10 ** Math.min(3, (String(value).split(".")[1] ?? "").length);
  return <span className="numeric">{format(Math.round(shown * step) / step)}</span>;
}
