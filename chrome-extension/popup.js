import { portalFor, scanOffers } from "./scanner.js";
import { scanBofADeals } from "./bofa-deals.js";
import { deadlinePattern } from "./deadline-pattern.js";
import { issuerFor, scanUniversal } from "./universal.js";
import { sealBatch, sessionFromCode } from "./transfer.js";

const ui = Object.fromEntries(["scan", "scanSelection", "status", "preview", "summary", "offers", "code", "send", "save",
  "unlinked", "linked", "link", "forget"]
  .map(id => [id, document.getElementById(id)]));
let batch = null;
let linked = null;

function showLink() {
  ui.unlinked.hidden = Boolean(linked);
  ui.linked.hidden = !linked;
}
chrome.storage.local.get("chromeLink").then(({chromeLink}) => {
  linked = chromeLink ?? null;
  showLink();
}).catch(error => report(error.message));

function report(text) {
  ui.status.textContent = text;
}

function lock(busy) {
  for (const control of [ui.scan, ui.scanSelection, ui.send, ui.save, ui.link, ui.forget]) control.disabled = busy;
}

ui.scan.addEventListener("click", () => captureOffers(false));
ui.scanSelection.addEventListener("click", () => captureOffers(true));

async function captureOffers(selectionOnly) {
  lock(true);
  batch = null;
  ui.preview.hidden = true;
  ui.send.hidden = true;
  try {
    const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
    const url = new URL(tab?.url || "about:blank");
    if (url.protocol !== "https:" || !url.hostname.includes(".") || url.username || url.password) {
      throw new Error("Open your bank’s offers page in an HTTPS tab first.");
    }
    const portal = selectionOnly ? null : portalFor(url);
    const target = { tabId: tab.id };
    if (!selectionOnly && url.hostname === "deals.merchant-rewards.com") {
      report("Reading the deal tiles and carousel pages…");
      const [entry] = await chrome.scripting.executeScript({ target, func: scanBofADeals, args: [url.origin, deadlinePattern] });
      const results = entry?.result;
      if (results?.offers?.length) {
        batch = { version: 1, issuer: results.issuer, product: null, offers: results.offers };
        if (batch.issuer === "other") batch.sourceHost = url.hostname;
        showPreview(results.reachedEnd);
        if (linked) await sendBatch();
        return;
      }
      if (results?.error) throw new Error(results.error);
    }
    if (portal) {
      report(`Reading ${portal.name}…`);
      const [entry] = await chrome.scripting.executeScript({ target, func: scanOffers, args: [portal.issuer, url.origin, deadlinePattern] });
      const result = entry?.result;
      if (result?.issuer === portal.issuer && result.offers?.length) {
        batch = { version: 1, issuer: result.issuer, product: result.product ?? null, offers: result.offers };
        showPreview(result.reachedEnd);
        if (linked) await sendBatch();
        return;
      }
    }
    report(selectionOnly ? "Reading the selected offer text…" : "Looking for offers on this page…");
    const [entry] = await chrome.scripting.executeScript({ target, func: scanUniversal, args: [url.origin, selectionOnly, deadlinePattern] });
    const result = entry?.result;
    if (!result || result.error) throw new Error(result?.error ?? "The scan could not finish.");
    if (!result.offers.length) {
      throw new Error("No offers were recognized. Try highlighting their names and terms, then use Scan selected offer text.");
    }
    batch = { version: 1, issuer: issuerFor(url.hostname), product: null, sourceHost: url.hostname, offers: result.offers };
    showPreview(result.reachedEnd);
    if (linked) await sendBatch();
  } catch (error) {
    report(error.message);
  } finally {
    lock(false);
  }
}

function showPreview(reachedEnd) {
  const { offers } = batch;
  const dated = offers.filter(offer => offer.expires).length;
  ui.summary.textContent = `${offers.length} offer${offers.length === 1 ? "" : "s"} · ${dated} with dates`;
  ui.offers.replaceChildren(...offers.map(offer => {
    const row = document.createElement("li");
    row.textContent = [offer.merchant, offer.terms, ...offer.expires.split("\n")].filter(Boolean).join(" · ");
    return row;
  }));
  ui.preview.hidden = false;
  const card = batch.product?.name ?? "Choose the card on your iPhone";
  const found = `${card}. Found ${offers.length} offers, ${dated} with dates.`;
  const next = batch.sourceHost ? "Review the preview. If the bank has another page, open it and scan again." :
    reachedEnd ? "Review before sending." : "Chrome couldn’t confirm it reached the end of the list.";
  report(`${found} ${next}`);
}

async function sendBatch() {
  if (!batch || !linked) return;
  ui.send.hidden = true;
  try {
    const packet = await sealBatch(linked, batch);
    report(`Sending ${batch.offers.length} offers to your iPhone…`);
    const result = await chrome.runtime.sendMessage({ type: "submit", linkID: linked.id, packet });
    if (result?.error || !result?.status) throw new Error(result?.error ?? "Couldn’t queue the offers.");
    const count = batch.offers.length;
    report(result.status === "saved"
      ? `Queued ${count} offers. Chrome will retry automatically.`
      : `Sent ${count} offers. Check Offers in Perkfolio on your iPhone.`);
  } catch (error) {
    ui.send.hidden = false;
    report(error.message);
  }
}

ui.send.addEventListener("click", async () => {
  lock(true);
  try { await sendBatch(); } finally { lock(false); }
});

ui.link.addEventListener("click", async () => {
  lock(true);
  try {
    if (!ui.code.value.trim().startsWith("PF2.")) {
      throw new Error("Copy the current one-time link code from Perkfolio on your iPhone.");
    }
    const link = sessionFromCode(ui.code.value);
    const result = await chrome.runtime.sendMessage({ type: "link", link });
    if (result?.error || result?.status !== "linked") throw new Error(result?.error ?? "Couldn’t link your iPhone.");
    linked = link;
    ui.code.value = "";
    showLink();
    if (batch) await sendBatch();
    else report("iPhone linked. New scans send automatically.");
  } catch (error) {
    report(error.message);
  } finally {
    lock(false);
  }
});

ui.forget.addEventListener("click", async () => {
  lock(true);
  try {
    const result = await chrome.runtime.sendMessage({ type: "forget" });
    if (result?.error || result?.status !== "forgotten") throw new Error(result?.error ?? "Couldn’t forget this link.");
    linked = null;
    ui.send.hidden = true;
    showLink();
    report("iPhone link removed from Chrome.");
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
