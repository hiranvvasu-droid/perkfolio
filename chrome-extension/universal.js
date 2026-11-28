// Recognized domains only narrow the wallet picker. The scan works on other HTTPS sites too.
export function issuerFor(host) {
  const issuers = {
    "americanexpress.com": "amex",
    "chase.com": "chase",
    "bankofamerica.com": "bankOfAmerica",
    "citi.com": "citi",
    "citibank.com": "citi",
    "usbank.com": "usBank",
    "wellsfargo.com": "wellsFargo",
    "capitalone.com": "capitalOne",
    "discover.com": "discover",
    "discovercard.com": "discover"
  };
  return Object.entries(issuers).find(([domain]) => host === domain || host.endsWith("." + domain))?.[1] ?? "other";
}

export async function scanUniversal(expectedOrigin, selectionOnly, deadlinePattern) {
  const entry = new URL(location.href);
  const sensitivePath = /(?:^|\/)(?:log-?in|sign-?in|sign-?on|authentication|passcode|password|verify-identity|security-check)(?:[/.]|$)/i;
  if (entry.protocol !== "https:" || entry.origin !== expectedOrigin ||
      sensitivePath.test(entry.pathname) ||
      document.querySelector('input[type="password"], input[autocomplete="one-time-code"]')) {
    return { error: "Finish signing in, then open your bank’s offers or deals page." };
  }

  const clean = (value, limit) => String(value || "")
    .replace(/(?:\d[ -]?){12,19}\d?/g, "[number removed]")
    .replace(/\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b/gi, "[email removed]")
    .replace(/\b(?:ending in|last four|last 4|(?:card|account|routing) (?:number|no\.?))\s*[:·-]?\s*(?:[*x•-]*\s*)?\d[\d -]{2,}/gi, "[number removed]")
    .replace(/[*x•]{2,}[\s-]*\d{4}\b/gi, "[number removed]")
    .replace(/\s+/g, " ").trim().slice(0, limit);
  const visible = node => node.getClientRects().length > 0 &&
    getComputedStyle(node).visibility !== "hidden" && !node.closest('[aria-hidden="true"],[hidden]');
  const label = node => clean(node.getAttribute("aria-label") || node.innerText, 160);
  const points = String.raw`(?:points?|miles?|(?:membership|bonus|reward) rewards? points?)`;
  const reward = new RegExp(
    String.raw`(?:\b(?:earn|get|receive|save|spend)\b.{0,135}?(?:[\$£€]\s*\d|\d\s*%|\d[\d,.]*\s*(?:[x×]|\b${points}\b))|(?:[\$£€]\s*\d[\d,.]*|\d+(?:[.,]\d+)?\s*%)\s*(?:cash\s*back|back|off|statement credit|reward)\b|\b\d[\d,.]*\s*(?:[x×]\s*(?:bonus\s+)?${points}|bonus\s+${points})\b)`, "i"
  );
  const dated = new RegExp(deadlinePattern, "i");
  const dateLabels = new RegExp(deadlinePattern, "gi");
  const dates = lines => [...new Set(Array.from(lines.join(" ").matchAll(dateLabels),
    match => match[1] + " " + match[2]))].slice(0, 4).join("\n");
  const excluded = /\b(?:balance|available credit|payment due|transaction history|statement balance|account number|card number|routing number|security code)\b/i;
  const chromeText = /^(?:all|new|available|activated|added|saved|featured|exclusive|personalized|see all|see more|show more|learn more|view(?: offer| deal)? details|details|shop now|add(?: to card)?|activate(?: deal)?|activated|terms(?: and conditions)?|conditions|online|in store|offers?|deals?|cash back|cashback|rewards?)$/i;
  const headings = 'h1,h2,h3,h4,h5,h6,[role="heading"]';
  const offerLabel = /(?:\b(?:offers?|deals?)\b|\bcash\s?back\b)/i;
  const sectionLabel = /\b(?:offers?|deals?)\b/i;
  const preciseRows = '[data-offer-id],[data-deal-id],[data-merchant-name],[data-testid*="offer-card" i],[data-testid*="deal-card" i],[data-testid*="offer-tile" i],[data-testid*="deal-tile" i],[class~="offer-card" i],[class~="deal-card" i],[class~="offer-tile" i],[class~="deal-tile" i]';
  const rowSelector = `${preciseRows},article,li,[role="listitem"]`;
  const ignoredAreas = 'header,footer,nav,aside,form,table,[role="navigation"],[role="banner"],[role="contentinfo"]';

  function isTitle(value) {
    return value.length > 1 && value.length <= 100 && /\p{L}/u.test(value) && !reward.test(value) &&
      !chromeText.test(value) && !excluded.test(value) && !dated.test(value) && !value.includes("[number removed]") &&
      !/^https?:/i.test(value);
  }

  const captured = new Map();
  function remember(merchant, terms, expires) {
    if (!isTitle(merchant) || !reward.test(terms) || excluded.test(terms)) return;
    const key = (merchant + "|" + terms).toLowerCase();
    const old = captured.get(key);
    if (captured.size < 500 || old) {
      captured.set(key, { merchant, terms, expires: expires || old?.expires || "", activated: false });
    }
  }

  if (selectionOnly) {
    const selected = window.getSelection()?.toString().slice(0, 120_000) ?? "";
    const lines = selected.split(/\r?\n/).map(line => clean(line, 280)).filter(Boolean);
    for (const [index, line] of lines.entries()) {
      if (!reward.test(line)) continue;
      let end = index + 1;
      while (end < lines.length && end < index + 5) {
        const withNext = [lines[end], lines[end + 1]].join(" ").match(dated);
        if (!withNext || withNext.index >= lines[end].length || reward.test(lines[end])) break;
        end += dated.test(lines[end]) ? 1 : 2;
      }
      const expires = dates(lines.slice(index, end));
      const inline = line.match(/^(.{2,100}?)(?:\s+[–—·-]\s+|:\s+)(.+)$/u);
      if (inline && reward.test(inline[2])) {
        remember(inline[1], inline[2], expires);
      } else if (index > 0) {
        remember(lines[index - 1], line, expires);
      }
    }
    if (!captured.size) return { error: "Select the merchant names and reward terms on the page, then try Scan selected offer text again." };
    return { offers: Array.from(captured.values()), reachedEnd: true };
  }

  const roots = () => {
    const candidates = new Set();
    for (const node of document.querySelectorAll(headings)) {
      if (!visible(node) || node.closest(ignoredAreas) || !offerLabel.test(label(node)) || label(node).length > 85) continue;
      // Require the heading's enclosing offers section, or a main offers view.
      const root = node.closest('section,[role="region"],[role="tabpanel"]') ?? node.closest('main,[role="main"]');
      if (root) candidates.add(root);
      else if (/^(?:all |your |my |available |featured |activated |added |cash back )*(?:[\p{L} -]{1,40} )?(?:offers|deals)$/iu.test(label(node))) {
        if (node.parentElement && node.parentElement !== document.body) candidates.add(node.parentElement);
        else if (node.matches("h1")) candidates.add(document.body);
      }
    }
    for (const node of document.querySelectorAll('main,section,[role="region"],[role="tabpanel"],[role="list"],ul,ol')) {
      if (!visible(node) || node.closest(ignoredAreas)) continue;
      const explicit = node.getAttribute("aria-label") || node.querySelector(":scope > h1,:scope > h2")?.innerText || "";
      if (sectionLabel.test(clean(explicit, 85))) candidates.add(node);
    }
    return Array.from(candidates);
  };

  function capture(node) {
    if (!visible(node) || node.closest(ignoredAreas) || node.querySelector('input,select,textarea')) return;
    if (node.querySelectorAll(rowSelector).length > 2) return;
    const lines = (node.innerText || "").split(/\r?\n/).map(line => clean(line, 280)).filter(Boolean);
    if (!lines.length || lines.length > 24) return;
    const terms = lines.find(line => reward.test(line) && !excluded.test(line));
    if (!terms) return;
    const merchantLabel = node.getAttribute("data-merchant-name") ??
      node.querySelector("[data-merchant-name]")?.getAttribute("data-merchant-name");
    const names = [clean(merchantLabel, 100),
      ...Array.from(node.querySelectorAll(headings)).filter(visible).map(label),
      ...lines.slice(0, lines.indexOf(terms)),
      ...Array.from(node.querySelectorAll('img[alt]')).filter(visible)
        .map(image => clean(image.alt.replace(/\s+logo$/i, ""), 100))];
    const merchant = names.find(isTitle);
    if (merchant) remember(merchant, terms, dates(lines));
  }

  let selectedRoots = roots();
  if (!selectedRoots.length) {
    return { error: "Open your bank’s offers list. If the layout is still unrecognized, highlight the offer text and use Scan selected offer text." };
  }

  const savedPositions = new Map();
  const rootScroller = document.scrollingElement;
  let reachedEnd = false;
  let stable = 0;
  const deadline = performance.now() + 20_000;
  try {
    while (performance.now() < deadline && location.href === entry.href) {
      const previous = captured.size;
      for (const root of selectedRoots) {
        // Some issuers use a button for the entire offer tile.
        for (const node of root.querySelectorAll(`${rowSelector},button,[role="button"]`)) capture(node);
      }
      if (captured.size >= 500) break;
      const scrollAreas = new Set([rootScroller]);
      for (const root of selectedRoots) {
        for (const node of [root, ...root.querySelectorAll('div,ul,ol,[role="list"]')]) {
          if (node.scrollHeight > node.clientHeight + 5 && node.clientHeight > 100 &&
              /^(?:auto|scroll)$/.test(getComputedStyle(node).overflowY)) scrollAreas.add(node);
        }
      }
      let moved = false;
      for (const area of scrollAreas) {
        if (!area || area.scrollTop >= area.scrollHeight - area.clientHeight - 5) continue;
        if (!savedPositions.has(area)) savedPositions.set(area, area.scrollTop);
        area.scrollBy({top: Math.max(280, area.clientHeight * 0.8), behavior: "instant"});
        moved = true;
        break;
      }
      stable = !moved && captured.size === previous ? stable + 1 : 0;
      if (stable >= 4) { reachedEnd = true; break; }
      await new Promise(resolve => setTimeout(resolve, moved ? 190 : 350));
      selectedRoots = roots();
    }
  } finally {
    for (const [area, top] of savedPositions) area.scrollTo({top, behavior: "instant"});
  }
  if (location.href !== entry.href) return { error: "The bank page changed during the scan. Open the offers list and try again." };
  return { offers: Array.from(captured.values()), reachedEnd };
}
