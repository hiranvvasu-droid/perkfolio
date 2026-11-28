// Bank of America's partner portal renders icon-only actions beside the deal cards.
export async function scanBofADeals(expectedOrigin, deadlinePattern) {
  const entry = new URL(location.href);
  if (entry.hostname !== "deals.merchant-rewards.com" || entry.origin !== expectedOrigin ||
      document.querySelector('input[type="password"],input[autocomplete="one-time-code"]')) return null;

  const clean = (value, size = 280) => String(value ?? "")
    .replace(/(?:\d[ -]?){12,19}\d?/g, "[number removed]")
    .replace(/\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b/ig, "[email removed]")
    .replace(/(?:\b(?:ending in|last four|last 4)\s*|[*x•]{2,}[\s-]*)\d{4}\b/ig, "")
    .replace(/\s+/g, " ").trim().slice(0, size);
  const visible = node => node.getClientRects().length > 0 &&
    getComputedStyle(node).visibility !== "hidden" && !node.closest('[hidden],[aria-hidden="true"]');
  const label = node => clean(node.getAttribute("aria-label") || node.getAttribute("title") || node.innerText, 140);
  const knownBank = /^https:\/\/(?:secure|online)\.bankofamerica\.com(?:\/|$)/i.test(document.referrer) ||
    Array.from(document.querySelectorAll('h1,h2,h3,[role="heading"],img[alt]')).some(node =>
      visible(node) && /\b(?:bank of america|bankamerideals|bofa rewards)\b/i.test(node.getAttribute("alt") || label(node)));
  // This partner serves several programs. The app asks for a card if issuer branding is unavailable.
  const issuer = knownBank ? "bankOfAmerica" : "other";
  const offers = new Map();
  const deadlineLabel = new RegExp(deadlinePattern, "gi");
  const reward = /(?:\$\s*\d[\d,.]*|\d+(?:[.,]\d+)?\s*%)\s*(?:cash\s*back|back|off|statement credit)\b/i;
  const ignored = /^(?:boosted|exclusive|new|featured|add|added|activate|activated|shop now|view deal|view details|cash back|learn more|\+|↗)\b.*$/i;
  const offerAnchor = 'a[href*="/offers/"]';
  const cardSelector = '[data-offer-id],[data-testid*="deal-card" i],[data-testid*="offer-card" i],article,li';
  const types = /^(?:online only|in[ -]store only|use link|must use link|shop online|auto activated)$/i;
  const original = { top: window.scrollY, left: window.scrollX };
  const pause = ms => new Promise(resolve => setTimeout(resolve, ms));

  function dealLink(node) {
    if (!node.matches(offerAnchor)) return false;
    const url = new URL(node.href, entry.origin);
    return url.origin === entry.origin && /^\/offers\/\d+(?:\/|$)/i.test(url.pathname);
  }

  function readDates(node) {
    const sources = [clean(node.innerText, 10_000), label(node),
      ...Array.from(node.querySelectorAll("[aria-label],[title],time[datetime]")).filter(visible).flatMap(element => {
        const caption = label(element);
        const date = element.getAttribute("datetime")?.match(/^20\d{2}-\d{2}-\d{2}/)?.[0];
        if (!date) return [caption];
        const before = element.previousElementSibling?.innerText ??
          (element.parentElement?.innerText ?? "").split(element.innerText)[0];
        return [caption, clean(before || caption, 50) + " " + date];
      })];
    return [...new Set(sources.flatMap(source => Array.from(source.matchAll(deadlineLabel),
      match => match[1] + " " + match[2])))].slice(0, 4).join("\n");
  }

  function saveOffer(name, headline, badge, dates) {
    if (!name || name.length > 100 || !/\p{L}/u.test(name) || name.startsWith("[")) return;
    const key = (name + "|" + headline).toLowerCase().replace(/\s+/g, " ");
    if (offers.size >= 500 && !offers.has(key)) return;
    const previous = offers.get(key);
    const terms = badge ? clean(headline + " · " + badge) : previous?.terms ?? headline;
    const expires = [...new Set([dates, previous?.expires].filter(Boolean).join("\n").split("\n"))].slice(0, 4).join("\n");
    offers.set(key, { merchant: name, terms, expires, activated: false });
  }

  function readAccessibleTile(node) {
    const region = node.closest('[role="menubar"],[role="list"],[role="grid"]');
    if (!region || !visible(node)) return;
    const text = clean(node.getAttribute("aria-label") || node.innerText, 250);
    const match = text.match(/^(?:(?:boosted|exclusive|new)\s+)*(.*?)\s+with\s+(.+?)(?:\s*,\s*Address\b.*)?$/i);
    if (!match) return;
    const headline = clean(match[1]);
    if (!reward.test(headline) && !/^(?:save now|shop now|special offer)$/i.test(headline)) return;
    const name = clean(match[2].split(new RegExp(deadlinePattern, "i"))[0].replace(/[,.·\s]+$/, ""), 100);
    const mode = label(region);
    const badge = /online shopping/i.test(mode) ? "Online only" : "";
    const tile = node.closest('[role="menuitem"],[role="listitem"],[role="gridcell"],[data-offer-id]') ?? node;
    saveOffer(name, headline, badge, readDates(tile));
  }

  function readCard(node, detail = false) {
    const lines = (node.innerText || "").split(/\r?\n/).map(line => clean(line)).filter(Boolean);
    if (!lines.length || (!detail && lines.length > 22)) return false;
    const fragments = Array.from(node.querySelectorAll('p,span,div,strong,b')).filter(element =>
      element.childElementCount === 0 && visible(element)).map(element => clean(element.innerText)).filter(Boolean);
    const headline = fragments.find(line => reward.test(line)) ?? lines.find(line => reward.test(line));
    if (!headline) return false;
    const name = [
      ...Array.from(node.querySelectorAll(detail ? 'h1,h2,[role="heading"]' : 'h2,h3,h4,h5,[role="heading"]'))
        .filter(visible).map(label),
      ...fragments.slice(0, fragments.indexOf(headline)),
      ...lines.slice(0, lines.indexOf(headline)),
      ...Array.from(node.querySelectorAll('img[alt]')).filter(visible)
        .map(img => clean(img.alt.replace(/\s+logo$/i, ""), 100))
    ].find(text => text.length >= 2 && text.length <= 100 && /\p{L}/u.test(text) &&
      !reward.test(text) && !ignored.test(text) && !types.test(text) && !text.startsWith("[") &&
      !/^(?:bank of america|bofa rewards|cash back deals|offer (?:details|terms)|deal details|terms and conditions)$/i.test(text));
    if (!name) return false;
    const badge = lines.find(line => types.test(line)) ??
      Array.from(node.querySelectorAll('[aria-label],[title]')).filter(visible).map(label).find(text => types.test(text));
    const dates = readDates(node);
    if (detail && !dates) return false;
    saveOffer(name, headline, badge, dates);
    return true;
  }

  if (/^\/offers\/\d+\/?$/i.test(entry.pathname)) {
    const detail = document.querySelector('main,[role="main"]');
    if (detail && readCard(detail, true)) return { issuer, product: null, offers: Array.from(offers.values()), reachedEnd: true };
    return { error: "A dated offer wasn’t recognized on this page. Open its terms, or select the merchant, reward and date, then scan the selected text." };
  }

  function capture() {
    for (const tile of document.querySelectorAll('[role="menubar"] [aria-label],[role="list"] [aria-label],[role="grid"] [aria-label],[role="menuitem"]')) {
      readAccessibleTile(tile);
    }
    for (const link of document.querySelectorAll(offerAnchor)) {
      if (!dealLink(link) || !visible(link)) continue;
      for (let node = link, step = 0; node && step < 5; node = node.parentElement, step++) {
        if (/^(BODY|MAIN|SECTION|HEADER|NAV|FOOTER)$/.test(node.tagName) ||
            Array.from(node.querySelectorAll(offerAnchor)).filter(dealLink).length > 1) break;
        const size = offers.size;
        readCard(node);
        if (offers.size > size) break;
      }
    }
    for (const tile of document.querySelectorAll(cardSelector)) {
      if (visible(tile) && !tile.querySelector(offerAnchor) && !tile.querySelector(cardSelector)) readCard(tile);
    }
  }

  // Only click a control that the page identifies as carousel navigation.
  // Never follow an offer link, activate a deal or open a merchant.
  function pageControls() {
    return Array.from(document.querySelectorAll('button,[role="button"]')).filter(node => {
      if (!visible(node) || node.closest(offerAnchor) || node.disabled || node.getAttribute("aria-disabled") === "true") {
        return false;
      }
      const text = label(node);
      if (/^(?:next (?:slide|page|carousel page|carousel slide|set of deals)|go to next (?:page|slide))\b/i.test(text)) return true;
      if (!/^next$/i.test(text)) return false;
      return Boolean(node.closest('[aria-roledescription="carousel"],[class*="carousel" i],[class*="pagination" i]'));
    });
  }

  const pagesVisited = new WeakMap();
  function nextCarousel() {
    for (const button of pageControls()) {
      const section = button.closest('[aria-roledescription="carousel"],section,[class*="carousel" i]') ?? button.parentElement;
      const visited = pagesVisited.get(button) ?? new Set();
      const page = Array.from(section.querySelectorAll(offerAnchor)).filter(link => dealLink(link) && visible(link))
        .map(link => new URL(link.href).pathname).slice(0, 36).join("|");
      if (visited.size >= 14 || (page && visited.has(page))) continue;
      visited.add(page || String(visited.size));
      pagesVisited.set(button, visited);
      return button;
    }
    return null;
  }
  let reachedEnd = false;
  let stable = 0;
  const deadline = performance.now() + 45_000;
  try {
    while (location.href === entry.href && performance.now() < deadline && offers.size < 500) {
      const before = offers.size;
      capture();
      const next = nextCarousel();
      if (next) {
        next.click();
        await pause(560);
        continue;
      }
      const page = document.scrollingElement;
      if (page && page.scrollTop < page.scrollHeight - page.clientHeight - 5) {
        window.scrollBy({top: Math.max(350, innerHeight * .85), behavior: "instant"});
        stable = 0;
        await pause(200);
        continue;
      }
      if (offers.size === before) stable++;
      else stable = 0;
      if (stable >= 5) {
        reachedEnd = !pageControls().length;
        break;
      }
      await pause(350);
    }
    if (location.href === entry.href) capture();
  } finally {
    if (location.href === entry.href) window.scrollTo({...original, behavior: "instant"});
  }
  if (location.href !== entry.href) return { error: "The bank page changed during the scan. Open All Deals and try again." };
  return { issuer, product: null, offers: Array.from(offers.values()), reachedEnd };
}
