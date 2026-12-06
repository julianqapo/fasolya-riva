// shop-pc/server/src/tests/endless-upload.ts — for the tests only: an upload that never ends, as someone on the shop's Wi-Fi could send
// to keep the PC busy (NOTHING STOPS THE PROGRAM, CLAUDE.md section 9). Used by lifecycle.test.ts, proxy.test.ts and guard.test.ts.
import { connect } from "node:net";

/** Sends an upload that never ends to `port` at `path`: what it was answered, and whether the PC closed the connection within 3 s. */
export async function endlessUpload(port: number, path: string) {
  const socket = connect(port, "127.0.0.1");
  let answer = "", closed = false, timer: NodeJS.Timeout | undefined;
  socket.on("data", (c) => { answer += c.toString("latin1"); });
  socket.on("error", () => undefined);   // writing after the PC closed it: the end this test waits for
  const ended = new Promise<void>((r) => socket.on("close", () => { closed = true; r(); }));
  await new Promise<void>((r) => socket.on("connect", r));
  socket.write(`POST ${path} HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Type: application/json\r\nTransfer-Encoding: chunked\r\n\r\n`);
  const chunk = Buffer.alloc(64 * 1024, 0x20), framed = Buffer.concat([Buffer.from(`${chunk.length.toString(16)}\r\n`), chunk, Buffer.from("\r\n")]);
  const pump = () => { if (!closed && socket.writable) socket.write(framed, () => { timer = setTimeout(pump, 1); }); };
  pump();
  await Promise.race([ended, new Promise((r) => setTimeout(r, 3000))]);
  clearTimeout(timer);
  socket.destroy();
  return { answer, closed };
}
