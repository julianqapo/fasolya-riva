// apps/staff/app/design/design.logic.ts — the design page's state: which modal is open and where it was opened from
// (so the point of light starts at that button), and the demo "Delete" that shows a loading button. No JSX.
"use client";
import { useCallback, useState } from "react";

export type Opened = { from: DOMRect | null } | null;

export function useDesign() {
  const [modal, setModal] = useState<Opened>(null);
  const [subModal, setSubModal] = useState<Opened>(null);
  const [deleting, setDeleting] = useState(false);

  const openModal = useCallback((from: DOMRect | null) => setModal({ from }), []);
  const closeModal = useCallback(() => { setSubModal(null); setModal(null); }, []);
  const openSubModal = useCallback((from: DOMRect | null) => setSubModal({ from }), []);
  const closeSubModal = useCallback(() => setSubModal(null), []);
  // a pretend request: the button shows its spinner and stays disabled, so one tap = one request
  const pretendDelete = useCallback(() => { setDeleting(true); setTimeout(() => setDeleting(false), 1500); }, []);

  return { modal, subModal, deleting, openModal, closeModal, openSubModal, closeSubModal, pretendDelete };
}
export type DesignState = ReturnType<typeof useDesign>;
