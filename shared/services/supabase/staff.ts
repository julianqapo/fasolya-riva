// shared/services/supabase/staff.ts — the Staff service on the cloud: reads the staff, the permission list and who holds
// which (their read policies limit them to the login's business), and changes them only through the database functions.
import type { SupabaseClient } from "@supabase/supabase-js";
import type { StaffDb } from "../staff.ts";
import type { LocalText } from "../text.ts";
import { caller } from "./rpc.ts";
import { allPages, PAGE } from "./pages.ts";

export function supabaseStaff(client: SupabaseClient, onLoginGone: (code: string) => void): StaffDb {
  const { call, rows } = caller(client, onLoginGone);
  return {
    async load() {
      const [staff, list, held] = await Promise.all([
        allPages((from) => rows<{ id: number; username: string; is_admin: boolean; is_active: boolean }[]>(client.from("staff")
          .select("id, username, is_admin, is_active").eq("is_deleted", false).order("id").range(from, from + PAGE - 1))),
        allPages((from) => rows<{ id: number; code: string; name: LocalText }[]>(client.from("access_list").select("id, code, name").order("id").range(from, from + PAGE - 1))),
        allPages((from) => rows<{ id_staff: number; id_access_list: number; is_active: boolean }[]>(client.from("access_permission")
          .select("id_staff, id_access_list, is_active").eq("is_active", true).order("id").range(from, from + PAGE - 1))),
      ]);
      return {
        permissions: list,
        staff: staff.map((s) => ({ id: s.id, username: s.username, isOwner: s.is_admin, isActive: s.is_active,
          permissions: s.is_admin ? list.map((p) => p.id) : held.filter((h) => h.id_staff === s.id).map((h) => h.id_access_list) })),
      };
    },
    async holds(idStaff, code) {
      // plain reads only (no filter on a joined table), so the shop PC answers them as the cloud does
      const [me, perm] = await Promise.all([
        rows<{ is_admin: boolean }[]>(client.from("staff").select("is_admin").eq("id", idStaff).limit(1)),
        rows<{ id: number }[]>(client.from("access_list").select("id").eq("code", code).limit(1)),
      ]);
      if (me[0]?.is_admin) return true;
      if (!me[0] || !perm[0]) return false;
      const held = await rows<{ id: number }[]>(client.from("access_permission").select("id").eq("id_staff", idStaff)
        .eq("id_access_list", perm[0].id).eq("is_active", true).limit(1));
      return held.length > 0;
    },
    async allowed(idStaff) {
      // plain reads only, as holds: the shop PC answers them as the cloud does
      const [me, list, mine] = await Promise.all([
        rows<{ is_admin: boolean }[]>(client.from("staff").select("is_admin").eq("id", idStaff).limit(1)),
        allPages((from) => rows<{ id: number; code: string; name: LocalText }[]>(client.from("access_list").select("id, code, name").order("id").range(from, from + PAGE - 1))),
        allPages((from) => rows<{ id_access_list: number }[]>(client.from("access_permission").select("id_access_list")
          .eq("id_staff", idStaff).eq("is_active", true).order("id").range(from, from + PAGE - 1))),
      ]);
      const ids = new Set(mine.map((m) => m.id_access_list));
      return { list, held: list.filter((p) => me[0]?.is_admin || ids.has(p.id)).map((p) => p.code) };
    },
    async add(username, password) {
      return (await call<{ id: number }>("add_staff", { p_username: username, p_password: password })).id;
    },
    async update(s, n) {
      await call("update_staff", { p_id_staff: s.id, p_username: n.username, p_password: n.password, p_is_active: n.isActive, p_is_deleted: n.removed });
    },
    async setPermission(idStaff, idPermission, on) {
      await call("set_staff_permission", { p_id_staff: idStaff, p_id_access_list: idPermission, p_is_active: on });
    },
  };
}
