import { relay } from "./transfer.js";

const alarmName = "perkfolio-offer-delivery";
const lifetime = 24 * 60 * 60 * 1000;
let pending = Promise.resolve();

function serialize(operation) {
  const result = pending.then(operation);
  pending = result.catch(() => {});
  return result;
}

async function post(link, action, body) {
  const response = await fetch(`${relay}/offer-sync/linked/${link.id}/${action}`, {
    method: "POST",
    headers: { "Content-Type": "application/json", Authorization: `Bearer ${link.token}` },
    body: JSON.stringify(body),
    credentials: "omit",
    cache: "no-store",
    signal: AbortSignal.timeout(15_000)
  });
  const result = await response.json();
  if (!response.ok) throw new Error(result.error || "Couldn’t reach your iPhone.");
  return result;
}

async function flush({ notifyFor = null } = {}) {
  const { chromeLink, outbox = [] } = await chrome.storage.local.get(["chromeLink", "outbox"]);
  let remaining = outbox.filter(item => item.expires > Date.now() && item.linkID === chromeLink?.id);
  let state = "saved";
  for (const item of [...remaining]) {
    try {
      const reply = await post(chromeLink, "status", { id: item.packet.id });
      const status = reply.status === "missing" ? (await post(chromeLink, "push", item.packet)).status : reply.status;
      if (status === "received") remaining = remaining.filter(entry => entry.packet.id !== item.packet.id);
      if (item.packet.id === notifyFor) state = status;
    } catch {
      // Chrome keeps the encrypted batch and tries again while the browser is running.
      break;
    }
  }
  await chrome.storage.local.set({ outbox: remaining });
  if (remaining.length) {
    if (!await chrome.alarms.get(alarmName)) await chrome.alarms.create(alarmName, { periodInMinutes: 5 });
  } else {
    await chrome.alarms.clear(alarmName);
  }
  return state;
}

chrome.runtime.onMessage.addListener((message, sender, sendResponse) => {
  if (sender.id !== chrome.runtime.id || !sender.url?.startsWith(chrome.runtime.getURL("popup.html"))) return;
  if (!["submit", "forget", "link"].includes(message.type)) return;
  serialize(async () => {
    if (message.type === "forget") {
      await chrome.storage.local.remove(["chromeLink", "outbox"]);
      await chrome.alarms.clear(alarmName);
      return { status: "forgotten" };
    }
    if (message.type === "link") {
      await post(message.link, "status", { id: "0".repeat(32) });
      await chrome.storage.local.set({ chromeLink: message.link, outbox: [] });
      await chrome.alarms.clear(alarmName);
      return { status: "linked" };
    }
    const { chromeLink, outbox = [] } = await chrome.storage.local.get(["chromeLink", "outbox"]);
    if (!chromeLink || chromeLink.id !== message.linkID) throw new Error("Link your iPhone before sending.");
    const fresh = outbox.filter(item => item.expires > Date.now() && item.linkID === chromeLink.id);
    if (fresh.length >= 6) throw new Error("Review the waiting batches on your iPhone before sending more.");
    await chrome.storage.local.set({
      outbox: [...fresh, { linkID: chromeLink.id, packet: message.packet, expires: Date.now() + lifetime }]
    });
    // The popup may close during delivery. Persist the alarm before making network requests.
    if (!await chrome.alarms.get(alarmName)) await chrome.alarms.create(alarmName, { periodInMinutes: 5 });
    return { status: await flush({ notifyFor: message.packet.id }) };
  }).then(sendResponse, error => sendResponse({ error: error.message }));
  return true;
});
chrome.alarms.onAlarm.addListener(alarm => {
  if (alarm.name === alarmName) serialize(() => flush()).catch(() => {});
});
chrome.runtime.onStartup.addListener(() => { serialize(() => flush()).catch(() => {}); });
