"use client";
// apps/customer/app/[slug]/(restaurant)/layout.tsx — the restaurant group's one guard (CLAUDE.md, Business types: the
// check lives only here, never in each page): a place that is not a restaurant sends the customer back to its own page.
// Why: a table with gifts and chat exists only at restaurants (GIFT WISH RULE, CUSTOMER CHAT RULE).
import { use, useEffect, useState, type ReactNode } from "react";
import { useRouter } from "next/navigation";
import { useCustomerServices } from "@fasolya/services/customer-services";
import { Splash } from "../../gate.tsx";

// places already found to be restaurants while the app is open: going back to one shows it at once, instead of a blank
// screen (no top bar, no bell) while the same answer is read again (owner, 2026-11-29). A business's type never changes.
const restaurants = new Set<string>();

export default function RestaurantOnly({ children, params }: { children: ReactNode; params: Promise<{ slug: string }> }) {
  const { slug } = use(params);
  const { place } = useCustomerServices();
  const router = useRouter();
  const [ok, setOk] = useState(() => restaurants.has(slug));
  useEffect(() => {
    setOk(restaurants.has(slug));
    let live = true;
    place.get(slug).then((p) => { if (!live) return; if (p?.type === "restaurant") { restaurants.add(slug); setOk(true); } else router.replace(`/${slug}`); },
      () => { if (live) setOk(true); });   // offline: the page itself shows the failure
    return () => { live = false; };
  }, [place, slug, router]);
  return ok ? <>{children}</> : <Splash />;   // nothing of another type's page flashes, and never a blank screen after scanning a table's code
}
