// apps/customer/app/[slug]/join/[id]/[token]/[token].sections.tsx — joining a table: "Joining your table…", or why it
// could not, with Try again and the place's menu, in the shared centred message (Empty) every page uses. Props in, callbacks out.
import { Armchair } from "lucide-react";
import { retryHelps } from "@fasolya/services/errors";
import { Button } from "../../../../ui.tsx";   // the shared Button, 48px tall under a finger (ui.tsx)
import { Empty } from "../../../../ui.tsx";
import type { T } from "../../../../customer-shell.tsx";
import type { JoinState } from "./[token].logic.ts";

export type ViewProps = { t: T; rtl: boolean; s: JoinState };

export function JoinBody({ t, s }: { t: T; s: JoinState }) {
  return (
    s.error
      ? <Empty icon={Armchair} title={t("failed")} line={t(s.error)} action={<>
          <Button touch data-help="to-place" onClick={s.toPlace}>{t("to_menu")}</Button>
          {retryHelps(s.error) && <Button touch variant="primary" data-help="retry" onClick={() => s.retry()}>{t("try_again")}</Button>}
        </>} />
      : <Empty icon={Armchair} title={t("joining")} line={t("joining_line")} />
  );
}
