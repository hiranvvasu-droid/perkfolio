import { portalFor, scanOffers } from "./scanner.js";
import { issuerFor, scanUniversal } from "./universal.js";
import { relay, sealBatch, sessionFromCode } from "./transfer.js";

const ui = Object.fromEntries(["scan", "scanSelection", "status", "preview", "summary", "offers", "code", "send", "save"]
  .map(id => [id, document.getElementById(id)]));
let batch = null;

function report(text) {
  ui.status.textContent = text;
}

function lock(busy) {
  for (const control of [ui.scan, ui.scanSelection, ui.send, ui.save]) control.disabled = busy;
}

ui.scan.addEventListener("click", () => captureOffers(false));
ui.scanSelection.addEventListener("click", () => captureOffers(true));

async function captureOffers(selectionOnly) {
  lock(true);
  batch = null;
  ui.preview.hidden = true;
  try {
    const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
    const url = new URL(tab?.url || "about:blank");
    if (url.protocol !== "https:" || !url.hostname.includes(".") || url.username || url.password) {
      throw new Error("Open your bank’s offers page in an HTTPS tab first.");
    }
    const portal = selectionOnly ? null : portalFor(url);
    const target = { tabId: tab.id };
    if (portal) {
      report(`Reading ${portal.name}…`);
      const [entry] = await chrome.scripting.executeScript({ target, func: scanOffers, args: [portal.issuer, url.origin] });
      const result = entry?.result;
      if (result?.issuer === portal.issuer && result.offers?.length) {
        batch = { version: 1, issuer: result.issuer, product: result.product ?? null, offers: result.offers };
        showPreview(result.reachedEnd);
        return;
      }
    }
    report(selectionOnly ? "Reading the selected offer text…" : "Looking for offers on this page…");
    const [entry] = await chrome.scripting.executeScript({ target, func: scanUniversal, args: [url.origin, selectionOnly] });
    const result = entry?.result;
    if (!result || result.error) throw new Error(result?.error ?? "The scan could not finish.");
    if (!result.offers.length) {
      throw new Error("No offers were recognized. Try highlighting their names and terms, then use Scan selected offer text.");
    }
    batch = { version: 1, issuer: issuerFor(url.hostname), product: null, sourceHost: url.hostname, offers: result.offers };
    showPreview(result.reachedEnd);
  } catch (error) {
    report(error.message);
  } finally {
    lock(false);
  }
}

function showPreview(reachedEnd) {
  const { offers } = batch;
  ui.summary.textContent = `Preview ${offers.length} offer${offers.length === 1 ? "" : "s"}`;
  ui.offers.replaceChildren(...offers.map(offer => {
    const row = document.createElement("li");
    row.textContent = `${offer.merchant} — ${offer.terms}`;
    return row;
  }));
  ui.preview.hidden = false;
  const card = batch.product?.name ?? "Choose the card on your iPhone";
  const found = `${card}. Found ${offers.length} offers.`;
  const next = batch.sourceHost ? "Review the preview. If the bank has another page, open it and scan again." :
    reachedEnd ? "Review before sending." : "Chrome couldn’t confirm it reached the end of the list.";
  report(`${found} ${next}`);
}

ui.send.addEventListener("click", async () => {
  if (!batch) return;
  lock(true);
  try {
    const session = sessionFromCode(ui.code.value);
    report("Encrypting and sending this batch…");
    const packet = await sealBatch(session, batch);
    const response = await fetch(`${relay}/offer-sync/${session.id}/push`, {
      method: "POST", headers: { "Content-Type": "application/json", Authorization: `Bearer ${session.token}` },
      body: JSON.stringify(packet), credentials: "omit", cache: "no-store",
      signal: AbortSignal.timeout(30_000)
    });
    if (!response.ok) {
      const details = await response.json().catch(() => ({}));
      if (response.status === 404 && details.error === "Endpoint not found.") {
        throw new Error("Browser sync is not deployed on this server. You can save the offer file instead.");
      }
      throw new Error(details.error ?? "Perkfolio couldn’t receive the batch.");
    }
    ui.code.value = "";
    report(`Sent ${batch.offers.length} offers. Open Perkfolio on iPhone and tap Receive offers.`);
  } catch (error) {
    report(error.message);
  } finally {
    lock(false);
  }
});

ui.save.addEventListener("click", () => {
  if (!batch) return;
  const url = URL.createObjectURL(new Blob([JSON.stringify(batch)], { type: "application/json" }));
  const link = document.createElement("a");
  link.href = url;
  link.download = "perkfolio-offers.json";
  link.click();
  setTimeout(() => URL.revokeObjectURL(url), 800);
  report("Offer file saved. AirDrop it to your iPhone or save it in iCloud Drive, then import it in Perkfolio.");
});
