// apps/customer/app/[slug]/(restaurant)/table/table.view.desktop.tsx — the table page on a large screen (Fresh): the
// tabs under the heading, each tab's list, and its card beside it (table.large.tsx). Props in, callbacks out.
import { TableLarge } from "./table.large.tsx";
import type { ViewProps } from "./table.sections.tsx";

export function TableDesktop(p: ViewProps) { return <TableLarge {...p} layout="desktop" />; }
