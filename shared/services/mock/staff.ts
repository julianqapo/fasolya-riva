// shared/services/mock/staff.ts — pretend staff, so the Staff page can be built and tested with no database (CLAUDE.md
// section 5). It answers like the database functions: a username not used in the business, capitals ignored
// (USERNAME_TAKEN), a strong password (WEAK_PASSWORD), the owner never suspended, removed or given permissions
// (ADMIN_LOCKED). The pretend login is the owner, who holds every permission.
import { DbError } from "../errors.ts";
import { passwordProblem, type Permission, type StaffDb, type StaffMember } from "../staff.ts";

const CODES = ["take_orders", "cancel_order_line", "take_payment", "cancel_payment", "give_discount", "write_off_bill", "corrections",
  "online_orders", "grant_permissions", "receive_stock", "stock_loss", "pay_suppliers", "cancel_supplier_payment", "expenses",
  "cancel_expense", "cash_drawer", "cancel_cash_drawer", "manage_menu", "manage_places", "manage_customers", "manage_printers", "view_reports"];

export function mockStaff({ delayMs = 300 }: { delayMs?: number } = {}): StaffDb {
  const permissions: Permission[] = CODES.map((code, i) => ({ id: i + 1, code, name: {} }));
  const all = permissions.map((p) => p.id);
  const people: (StaffMember & { removed: boolean })[] = [
    { id: 1, username: "riva", isOwner: true, isActive: true, permissions: all, removed: false },
    { id: 2, username: "sara", isOwner: false, isActive: true, permissions: [1, 3, 5], removed: false },
    { id: 3, username: "omar", isOwner: false, isActive: false, permissions: [1], removed: false },
  ];
  const wait = <T,>(value: () => T) => new Promise<T>((resolve, reject) =>
    setTimeout(() => { try { resolve(value()); } catch (e) { reject(e); } }, delayMs));
  const nameOk = (u: string) => /^[a-z0-9._-]{3,40}$/.test(u.trim().toLowerCase());
  const taken = (u: string, except: number | null) => people.some((p) => !p.removed && p.id !== except && p.username === u.trim().toLowerCase());
  const find = (id: number) => { const p = people.find((x) => x.id === id && !x.removed); if (!p) throw new DbError("NOT_FOUND"); return p; };

  return {
    load: () => wait(() => ({ permissions, staff: people.filter((p) => !p.removed).map(({ removed: _r, ...p }) => ({ ...p, permissions: [...p.permissions] })) })),
    add: (username, password) => wait(() => {
      if (!nameOk(username)) throw new DbError("INVALID_VALUE");
      if (taken(username, null)) throw new DbError("USERNAME_TAKEN");
      if (passwordProblem(password)) throw new DbError("WEAK_PASSWORD");
      const id = Math.max(...people.map((p) => p.id)) + 1;
      people.push({ id, username: username.trim().toLowerCase(), isOwner: false, isActive: true, permissions: [], removed: false });
      return id;
    }),
    update: (s, n) => wait(() => {
      const p = find(s.id);
      if (p.isOwner && (!n.isActive || n.removed)) throw new DbError("ADMIN_LOCKED");
      if (!nameOk(n.username)) throw new DbError("INVALID_VALUE");
      if (taken(n.username, s.id)) throw new DbError("USERNAME_TAKEN");
      if (n.password !== null && passwordProblem(n.password)) throw new DbError("WEAK_PASSWORD");
      Object.assign(p, { username: n.username.trim().toLowerCase(), isActive: n.isActive, removed: n.removed });
    }),
    setPermission: (idStaff, idPermission, on) => wait(() => {
      const p = find(idStaff);
      if (p.isOwner) throw new DbError("ADMIN_LOCKED");
      if (!permissions.some((x) => x.id === idPermission)) throw new DbError("NOT_FOUND");
      p.permissions = on ? [...new Set([...p.permissions, idPermission])] : p.permissions.filter((x) => x !== idPermission);
    }),
  };
}
