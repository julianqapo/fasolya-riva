// apps/staff/app/(restaurant)/bill/bill.view.windows.tsx — every window of the Bill page, placed once by each view.
import { PhotoWindow, CartWindow, CloseWindow, JoinWindow, DiscountWindow, LineWindow, MoneyWindow, MoveWindow, PayWindow, SheetWindow } from "./bill.windows.tsx";
import type { P } from "./bill.sections.tsx";

export function BillWindows(p: P) {
  return <><PhotoWindow {...p} /><CartWindow {...p} /><SheetWindow {...p} /><LineWindow {...p} /><DiscountWindow {...p} /><PayWindow {...p} /><MoneyWindow {...p} /><CloseWindow {...p} /><MoveWindow {...p} /><JoinWindow {...p} /></>;
}
