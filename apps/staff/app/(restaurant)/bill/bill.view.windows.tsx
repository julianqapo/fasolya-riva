// apps/staff/app/(restaurant)/bill/bill.view.windows.tsx — every window of the Bill page, placed once by each view.
import { AddWindow, CloseWindow, DiscountWindow, LineWindow, MoneyWindow, PayWindow } from "./bill.windows.tsx";
import type { P } from "./bill.sections.tsx";

export function BillWindows(p: P) {
  return <><AddWindow {...p} /><LineWindow {...p} /><DiscountWindow {...p} /><PayWindow {...p} /><MoneyWindow {...p} /><CloseWindow {...p} /></>;
}
