import { relay, sealBatch, sessionFromCode } from "./transfer.js";

const ui = Object.fromEntries(["scan", "status", "preview", "summary", "offers", "code", "send", "save"]
  .map(id => [id, document.getElementById(id)]));
let batch = null;
let reachedEnd = false;

function report(text) {
  ui.status.textContent = text;
}

function lock(busy) {
  for (const control of [ui.scan, ui.send, ui.save]) control.disabled = busy;
}

ui.scan.addEventListener("click", async () => {
  lock(true);
  batch = null;
  ui.preview.hidden = true;
  report("Reading offers and opening additional pages…");
  try {
    const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
    const url = new URL(tab?.url || "about:blank");
    if (url.protocol !== "https:" || url.hostname !== "global.americanexpress.com" ||
        !/^\/card-offers(?:\/|$)/i.test(url.pathname)) {
      throw new Error("Open Amex Offers → View All in this tab before scanning.");
    }
    const [entry] = await chrome.scripting.executeScript({ target: { tabId: tab.id }, files: ["scanner.js"] });
    if (!entry?.result || entry.result.error) throw new Error(entry?.result?.error ?? "The scan could not finish.");
    const { offers } = entry.result;
    reachedEnd = entry.result.reachedEnd;
    if (!offers.length) throw new Error("No offer rows were recognized. Try View All or Added to Card and make sure the list is visible.");
    batch = { version: 1, issuer: "amex", product: entry.result.product ?? null, offers };
    ui.summary.textContent = `Preview ${offers.length} offer${offers.length === 1 ? "" : "s"}`;
    ui.offers.replaceChildren(...offers.map(offer => {
      const row = document.createElement("li");
      row.textContent = `${offer.merchant} — ${offer.terms}`;
      return row;
    }));
    ui.preview.hidden = false;
    const product = batch.product?.name ?? "Card not identified";
    report(reachedEnd ? `${product}. Found ${offers.length} offers. Review before sending.` :
      `${product}. Found ${offers.length} offers. Chrome couldn’t confirm it reached the end of the list.`);
  } catch (error) {
    report(error.message);
  } finally {
    lock(false);
  }
});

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
  link.download = "perkfolio-amex-offers.json";
  link.click();
  setTimeout(() => URL.revokeObjectURL(url), 800);
  report("Offer file saved. AirDrop it to your iPhone or save it in iCloud Drive, then import it in Perkfolio.");
});
