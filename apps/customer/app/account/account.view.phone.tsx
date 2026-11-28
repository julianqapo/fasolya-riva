// apps/customer/app/account/account.view.phone.tsx — Account on a phone (Fresh): one centred column of grouped
// lists (the profile card, Choices, For orders, Your data); each row opens its window (a sheet on the phone). Props in, callbacks out.
import { CustomerShell } from "../customer-shell.tsx";
import { Frame } from "../frame.tsx";
import { accountHelp } from "./account.help.ts";
import { AccountBody, AccountWindows, type ViewProps } from "./account.sections.tsx";

export function AccountPhone(p: ViewProps) {
  return (
    <CustomerShell t={p.t} rtl={p.rtl} layout="phone" help={accountHelp} title={p.t("title")} subtitle={p.t("subtitle")} buttons={<Frame t={p.t} />}>
      <AccountBody {...p} />
      <AccountWindows {...p} />
    </CustomerShell>
  );
}
