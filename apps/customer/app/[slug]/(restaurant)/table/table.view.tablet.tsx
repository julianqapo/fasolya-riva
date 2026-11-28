// apps/customer/app/[slug]/(restaurant)/table/table.view.tablet.tsx — the table page on a tablet (Fresh): the tabs
// under the heading, each tab's list, and its card beside it (table.large.tsx). Props in, callbacks out.
import { TableLarge } from "./table.large.tsx";
import type { ViewProps } from "./table.sections.tsx";

export function TableTablet(p: ViewProps) { return <TableLarge {...p} layout="tablet" />; }
