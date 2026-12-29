// apps/customer/app/[slug]/[slug].logic.ts — a place's own page, go.fasolya.com/<organization_slug> (a QR code, a
// shared link, the staff Menu page's QR code): anyone may look at the whole menu, signed in or not (BUSINESS DIRECTORY RULE:
// LOOK BEFORE SIGNING IN); an account is needed only to order: a visitor's Add opens "Sign in to order" instead of filling a
// basket (owner, 2026-12-11), and its Sign in goes to the login page and back here. Its menu and the order: useOrder
// (order.logic.ts). Here: the pin star (search_businesses tells whether it is pinned), the phone's order screen, and
// after an order, Orders. Data only through useCustomerServices().
"use client";
import { useCallback, useEffect, useRef, useState } from "react";
import { useRouter } from "next/navigation";
import { useCustomerServices } from "@fasolya/services/customer-services";
import { errorCode } from "@fasolya/services/errors";
import { useToast } from "@fasolya/ui/components/Toast";
import { orderErrorKey, useOrder } from "../order.logic.ts";
import { useSession } from "../session.tsx";
import { typeOf } from "../../business-types/index.ts";
import { useStored } from "@fasolya/ui/stored";
import { OPENED_PLACE } from "../customer-shell.tsx";
import { addAnswer } from "./[slug].visitor.ts";

export function usePlacePage(slug: string, t: (k: string, v?: Record<string, string | number>) => string) {
  const o = useOrder(slug);
  const { places } = useCustomerServices();
  const router = useRouter();
  const toast = useToast();
  const [pinned, setPinned] = useState(false);
  const [orderOpen, setOrderOpen] = useState(false);   // the phone's full-screen order
  // a place was opened: from now on the install banner may show (CLAUDE.md section 6, Install guide)
  const [, setOpened] = useStored(OPENED_PLACE, "0");
  useEffect(() => { if (o.place) setOpened("1"); }, [o.place]);   // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => {
    if (!o.place || !o.signedIn) { setPinned(false); return; }
    let live = true;
    void places.search({ text: slug, type: "", near: null, offset: 0 })
      .then((r) => { if (live) setPinned(!!r.results.find((p) => p.slug === slug)?.pinned); }, () => {});
    return () => { live = false; };
  }, [places, slug, o.place, o.signedIn]);

  const { ready, failed, retry } = useSession();
  /** True once someone is signed in; a visitor is sent to the login, and back here. A sign-in not read yet, or that could not
   *  be, sends nobody away: a customer who is signed in is never asked for their email again. */
  const signedIn = useCallback(() => {
    if (o.signedIn) return true;
    if (!ready) { toast(t(failed ?? "loading"), failed ? "danger" : undefined); if (failed) retry(); return false; }
    o.keepKind();
    router.push(`/login?next=/${slug}`);
    return false;
  }, [o, ready, failed, retry, router, slug, toast, t]);

  // a visitor's Add (owner, 2026-12-11), or the Sign in in the top bar (owner, 2026-12-20; `visitor`: shown only once the
  // sign-in was read and nobody is signed in): nothing goes in a basket; "Sign in to order" opens, and its Sign in goes to the
  // login and back to this menu. Why: a visitor could fill a whole basket and only learn at Place order that ordering needs
  // an account. A sign-in not read yet sends nobody away and asks nothing (signedIn above: it says loading, or why not).
  const [askSignIn, setAskSignIn] = useState(false);
  const add = useCallback((id: number) => {
    const a = addAnswer(o.signedIn, ready);
    if (a === "add") o.add(id);
    else if (a === "ask_sign_in") setAskSignIn(true);
    else signedIn();   // still reading the sign-in: says loading, or why it could not be read
  }, [o, ready, signedIn]);
  const goSignIn = useCallback(() => { setAskSignIn(false); signedIn(); }, [signedIn]);

  const pinning = useRef(false);
  const pin = useCallback(async () => {
    if (!o.place || !signedIn() || pinning.current) return;
    pinning.current = true;
    const on = !pinned;
    setPinned(on);
    try { await places.pin(o.place.id, on); toast(t(on ? "pinned" : "unpinned", { name: o.place.name })); }
    catch (e) { setPinned(!on); toast(t(orderErrorKey(errorCode(e))), "danger"); }   // the same refusals a place answers to an order
    finally { pinning.current = false; }
  }, [o.place, signedIn, pinned, places, toast, t]);

  const placeOrder = useCallback(async () => {
    if (!signedIn()) return;
    const name = o.place?.name ?? "";
    const sent = await o.send();   // "already": an earlier try went through (its reply was lost); it is in Orders
    if (sent) { setOrderOpen(false); toast(t(sent === "already" ? "order_already_sent" : "order_sent", { name })); router.push("/orders"); }
  }, [o, signedIn, router, toast, t]);

  return { o: { ...o, add }, visitor: ready && !o.signedIn, askSignIn, closeSignIn: () => setAskSignIn(false), goSignIn, pinned, pin, orderOpen, openOrder: () => setOrderOpen(true), closeOrder: () => setOrderOpen(false), placeOrder,
    supported: !!o.place && !!typeOf(o.place.type), back: () => router.push("/") };
}
export type PlacePageState = ReturnType<typeof usePlacePage>;
