// shared/ui/camera.ts — the camera behind a Scan window (the customer app's Scan, frame.tsx; the staff Reservation History's Scan): asked for when its window opens, and always off once the window is
// closed, also when the phone gives the camera only after that. Its own file so it is tested without a phone (camera.test.ts).
// Example: a customer taps Scan, changes their mind while the phone still asks "Allow camera?", then allows it: the camera's
// light stayed on until the app was closed.
type Stream = { getTracks(): { stop(): void }[] };

/** `ask` is undefined where the browser has no camera to give. Returns what closes it. */
export function openCamera<S extends Stream>(ask: (() => Promise<S>) | undefined, show: (s: S) => void, blocked: () => void): () => void {
  let open = true, stream: S | null = null;
  const stop = (s: S | null) => s?.getTracks().forEach((x) => x.stop());
  if (!ask) blocked();
  else ask().then((s) => { if (open) { stream = s; show(s); } else stop(s); }, () => { if (open) blocked(); });
  return () => { open = false; stop(stream); stream = null; };
}
