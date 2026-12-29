// apps/staff/app/(shared)/suppliers/supplier/supplier.lines.tsx — the supplier's paper in one window (owner, 2026-12-14): the
// New invoice and Receive stock windows both draw it. On top, one field finds a product by its name or its barcode (a scanner
// gun types the code and Enter here), Scan opens the camera, New product adds one the menu does not have yet; under it, one
// card per line: the product (a new one: its name, section and unit), how many, the total on the paper, the expiry and the
// barcode on the box (its own Scan inside the field). The camera window reads barcodes with zxing (barcode-detector), its
// wasm served from the app's own files so a shop PC with no internet still reads them. Props in, callbacks out.
import { useEffect, useRef, useState } from "react";
import { Barcode, PackagePlus, Plus, ScanBarcode, ScanLine, Search, Trash2, TriangleAlert } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { Modal } from "@fasolya/ui/components/Modal";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { Select } from "@fasolya/ui/components/Select";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { openCamera } from "@fasolya/ui/camera";
import { formatMoney, type Language } from "@fasolya/ui/i18n";
import type { StockProduct } from "@fasolya/services/suppliers";
import type { MenuSection } from "@fasolya/services/menu";
import { pickText } from "@fasolya/services/text";
import { retryHelps } from "@fasolya/services/errors";
import { twoReads, UNITS, type Paper } from "./supplier.paper.ts";
import type { T } from "./supplier.sections.tsx";
import styles from "./supplier.module.css";

type Props = { t: T; language: Language; touch: boolean; paper: Paper; products: StockProduct[] | null; productsFailed: boolean;
  retryProducts: () => void; sections: MenuSection[] | null; sectionsError: string | null; currency: string };

/** The lines of the paper, with the field that adds them. */
export function PaperLines({ t, language, touch, paper, products, productsFailed, retryProducts, sections, sectionsError, currency }: Props) {
  const name = (id: number | null) => pickText(products?.find((x) => x.id === id)?.name, language);
  const open = paper.search.trim() !== "" || paper.pending !== null;
  return (
    <div className={styles.paper}>
      <div className={styles.finder}>
        <div className={styles.searchField}><Icon icon={Search} size={18} />
          <Input label={t("find_product")} touch={touch} value={paper.search} enterKeyHint="done"
            onChange={(e) => paper.setSearch(e.target.value)} onKeyDown={(e) => { if (e.key === "Enter") { e.preventDefault(); paper.enter(); } }} /></div>
        <Button touch={touch} data-help="paper-scan" onClick={() => paper.openScan("add")}><Icon icon={ScanBarcode} />{t("scan")}</Button>
        <Button touch={touch} data-help="paper-new" disabled={!sections?.length} onClick={paper.addNew}><Icon icon={Plus} />{t("new_product")}</Button>
      </div>
      {/* the products found, opened only while something is typed or a scanned code waits for its product */}
      <Reveal show={open}>
        <div className={styles.found}>
          {paper.pending && <p className={styles.pending}><Icon icon={Barcode} />{t("code_unknown", { code: paper.pending })}</p>}
          {products === null && !productsFailed && [0, 1].map((i) => <Skeleton key={i} height={44} radius={10} />)}
          {paper.matches.map((x) => (
            <button key={x.id} type="button" data-help="paper-pick" className={styles.pick} onClick={() => paper.addKnown(x)}>
              <span className={styles.name}>{pickText(x.name, language)}</span>
              <span className={styles.meta}>{t(`unit.${x.unit}`)}{x.barcode ? ` · ${x.barcode}` : ""}</span></button>
          ))}
          {paper.search.trim() !== "" && paper.matches.length === 0 && products !== null && <p className={styles.hint}>{t("none_found")}</p>}
        </div>
      </Reveal>
      <Reveal show={productsFailed}>
        <p className={styles.hint}>{t("products_failed")} <Button touch={touch} data-help="obvious" onClick={retryProducts}>{t("retry")}</Button></p>
      </Reveal>
      <Reveal show={!!sectionsError && !productsFailed}>
        <p className={styles.hint} role="alert">{sectionsError ? t(sectionsError) : ""} {retryHelps(sectionsError) && <Button touch={touch} data-help="obvious" onClick={retryProducts}>{t("retry")}</Button>}</p>
      </Reveal>

      <div className={styles.paperLines}>
        {paper.lines.length === 0 && <p className={styles.emptyLines}><Icon icon={PackagePlus} />{t("lines_empty")}</p>}
        {paper.lines.map((l, i) => (
          <div key={l.key} className={`${styles.lineCard} ${paper.badLine === l.key ? styles.lineBad : ""}`}>
            <div className={styles.lineHead}>
              <span className={styles.lineNum}>{i + 1}</span>
              {l.idProduct !== null
                ? <span className={styles.name}>{name(l.idProduct)}</span>
                : <span className={styles.newTag}>{t("new_product")}</span>}
              <Button variant="quietDanger" touch={touch} data-help="paper-remove" aria-label={t("remove_line")} onClick={() => paper.removeLine(l.key)}>
                <Icon icon={Trash2} /></Button>
            </div>
            {l.idProduct === null && (
              <div className={styles.lineNew}>
                <Input label={t("product_name")} touch={touch} value={l.name} onChange={(e) => paper.setLine(l.key, "name", e.target.value)} />
                <Select label={t("section")} touch={touch} value={l.idMenu === null ? "" : String(l.idMenu)} placeholder={t("choose")}
                  options={(sections ?? []).map((x) => ({ value: String(x.id), label: pickText(x.name, language) }))}
                  onChange={(e) => paper.setLine(l.key, "idMenu", Number(e.target.value))} />
                <Select label={t("unit")} touch={touch} value={l.unit} options={UNITS.map((u) => ({ value: u, label: t(`unit.${u}`) }))}
                  onChange={(e) => paper.setLine(l.key, "unit", e.target.value as typeof l.unit)} />
              </div>
            )}
            <div className={styles.lineFields}>
              <Input label={t("quantity", { unit: t(`unit.${l.unit}`) })} touch={touch} inputMode="decimal" dir="ltr" value={l.quantity}
                onChange={(e) => paper.setLine(l.key, "quantity", e.target.value)} />
              <Input label={t("line_total", { code: currency })} touch={touch} inputMode="decimal" dir="ltr" value={l.total}
                onChange={(e) => paper.setLine(l.key, "total", e.target.value)} />
              <Input label={t("expiry")} touch={touch} type="date" dir="ltr" value={l.expiry} onChange={(e) => paper.setLine(l.key, "expiry", e.target.value)} />
              {/* a code already saved on the product is shown, never changed here (PRODUCT_HAS_BARCODE) */}
              <Input label={t("barcode")} touch={touch} dir="ltr" value={l.barcode} readOnly={l.savedCode !== null}
                onChange={(e) => paper.setLine(l.key, "barcode", e.target.value)}
                end={l.savedCode === null ? <button type="button" className={styles.inScan} data-help="paper-scan-line" aria-label={t("scan_line")}
                  onClick={() => paper.openScan(l.key)}><Icon icon={ScanLine} size={18} /></button> : undefined} />
            </div>
          </div>
        ))}
      </div>
      <div className={styles.paperSum}><span>{t("lines_count", { n: paper.lines.length })}</span>
        <b>{formatMoney(paper.sum, currency, language)}</b></div>
    </div>
  );
}

let zxingReady = false;
/** The barcode reader: always zxing (barcode-detector's ponyfill never uses the browser's own reader), from the app's own wasm
 *  file. For a line barcode it takes a code only when two lines across it read the same (zxing's minLineCount, 2). */
async function detector() {
  const formats = ["ean_13", "ean_8", "upc_a", "upc_e", "code_128", "code_39", "code_93", "itf", "codabar", "qr_code", "data_matrix"] as const;
  const mod = await import("barcode-detector/ponyfill");
  if (!zxingReady) {
    // never the library's internet address: a shop PC with no internet still reads codes (Local address and HTTPS)
    mod.prepareZXingModule({ overrides: { locateFile: (path: string, prefix: string) => (path.endsWith(".wasm") ? "/zxing_reader.wasm" : prefix + path) } });
    zxingReady = true;
  }
  return new mod.BarcodeDetector({ formats: [...formats] });
}

/** The camera window, opened over the paper: reads four times a second until two pictures in a row read the same code
 *  (twoReads), then closes (camera.ts). */
export function ScanCode({ t, touch, paper, context }: { t: T; touch: boolean; paper: Paper; context: string }) {
  const video = useRef<HTMLVideoElement>(null);
  const [blocked, setBlocked] = useState(false);
  const target = useRef(paper.scan); if (paper.scan !== null) target.current = paper.scan;
  const found = useRef(paper.scanned); found.current = paper.scanned;
  const on = paper.scan !== null;
  useEffect(() => {
    if (!on) return;
    let live = true, timer: ReturnType<typeof setTimeout> | undefined;
    setBlocked(false);
    const camera = navigator.mediaDevices as MediaDevices | undefined;   // none on a page without https (the emergency page)
    // a sharp picture: HD where the camera has it (else its best), so a small code on a tin is still read up close
    const wanted = { video: { facingMode: "environment", width: { ideal: 1920 }, height: { ideal: 1080 } } };
    const close = openCamera(camera && (() => camera.getUserMedia(wanted)), async (stream) => {
      if (!video.current) return;
      // keeps focusing as the box moves closer, where the camera can; one that cannot opens as it is
      for (const track of stream.getVideoTracks()) void track.applyConstraints({ advanced: [{ focusMode: "continuous" } as MediaTrackConstraintSet] }).catch(() => {});
      video.current.srcObject = stream; await video.current.play().catch(() => {});
      const read = await detector().catch(() => null);
      if (!read) { stream.getTracks().forEach((tr) => tr.stop()); if (live) setBlocked(true); return; }
      const agreed = twoReads();
      const look = async () => {
        const v = video.current;
        if (!live || !v) return;
        if (v.videoWidth) {
          const codes = await read.detect(v).catch(() => []);
          const code = agreed(codes[0]?.rawValue);
          if (live && code) { found.current(code, target.current ?? "add"); return; }
        }
        timer = setTimeout(() => void look(), 250);
      };
      void look();
    }, () => { if (live) setBlocked(true); });
    return () => { live = false; clearTimeout(timer); close(); };
  }, [on]);
  return (
    <Modal help={null} open={on} onClose={paper.closeScan} title={t("scan_title")} icon={ScanBarcode} context={context} closeLabel={t("close")}
      footer={<Button touch={touch} data-help="obvious" onClick={paper.closeScan}>{t("cancel")}</Button>}>
      <div className={styles.form}>
        <div className={`${styles.cam} ${blocked ? styles.camOff : ""}`}>
          <video ref={video} playsInline muted />
          <div className={styles.aim} />
        </div>
        <p className={styles.camLine}>{t("scan_line_hint")}</p>
        <Reveal show={blocked}><p className={styles.camError} role="alert"><Icon icon={TriangleAlert} />{t("error.CAMERA_BLOCKED")}</p></Reveal>
      </div>
    </Modal>
  );
}
