// shared/ui/components/QrCode.tsx — a QR code drawn as one SVG path (qr.ts makes its squares): the join code of a bill,
// shown by the staff Bill and by the customer's table page (sql/tables/join_table.sql, HOW A CUSTOMER JOINS A BILL).
// Always dark squares on a light card, in both themes (in a dark theme the two tokens swap), with a quiet margin of 4
// squares: cameras read that best; a light-on-dark code fails on many phones. (Not CSS light-dark(): the apps' CSS
// build rewrites it into variables that only its own color-scheme rules set, so it came out transparent.)
import { useMemo } from "react";
import { qrMatrix } from "../qr.ts";
import { useAppearance } from "../appearance.tsx";
import styles from "./QrCode.module.css";

export function QrCode({ text, label, size = 200 }: { text: string; label: string; size?: number }) {
  const dark = useAppearance().theme.scheme === "dark";
  const { n, d } = useMemo(() => {
    const m = qrMatrix(text);
    let path = "";
    m.forEach((row, y) => row.forEach((on, x) => { if (on) path += `M${x + 4} ${y + 4}h1v1h-1z`; }));
    return { n: m.length + 8, d: path };
  }, [text]);
  return (
    <svg className={`${styles.qr} ${dark ? styles.dark : ""}`} viewBox={`0 0 ${n} ${n}`} width={size} height={size} role="img" aria-label={label} shapeRendering="crispEdges">
      <path d={d} />
    </svg>
  );
}
