// The scanner function is injected into the current tab's isolated extension world.
export function portalFor(url) {
  if (url.protocol !== "https:" || url.port) return null;
  if (url.hostname === "global.americanexpress.com" && /^\/card-offers(?:\/|$)/i.test(url.pathname)) {
    return { issuer: "amex", name: "Amex Offers" };
  }
  if (/^(?:secure\.bankofamerica\.com|online\.bankofamerica\.com|deals\.merchant-rewards\.com)$/.test(url.hostname)
      && !/^\/(?:login|logout)(?:\/|$)/i.test(url.pathname)) {
    return { issuer: "bankOfAmerica", name: "Bank of America Cash Back Deals" };
  }
  return null;
}

export async function scanOffers(issuer, expectedOrigin, deadlinePattern) {
  const entry = new URL(location.href);
  const deadlineLabel = new RegExp(deadlinePattern, "gi");
  const amex = issuer === "amex";
  const bank = amex ? "Amex" : "Bank of America";
  const instructions = amex ? "Open Amex Offers → View All, then run the scan." :
    "In Bank of America, open Rewards & Deals → Cash Back Deals → All Deals, then scan the tab that shows the deals.";
  if (entry.origin !== expectedOrigin || !["amex", "bankOfAmerica"].includes(issuer) ||
      document.querySelector('form input[type="password"]') ||
      (amex && !/^\/card-offers(?:\/|$)/i.test(entry.pathname))) {
    return { error: instructions };
  }

  const clean = (value, limit) => String(value || "")
    .replace(/(?:\d[ -]?){12,19}\d?/g, "[number removed]")
    .replace(/\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b/gi, "[email removed]")
    .replace(/\b(?:ending in|last four|last 4)\s*(?:digits\s*)?[:·-]?\s*\d{4}\b/gi, "")
    .replace(/\s+/g, " ").trim().slice(0, limit);
  const label = element => clean(element.getAttribute("aria-label") || element.innerText, 150);
  const shown = element => element.getClientRects().length > 0 &&
    getComputedStyle(element).visibility !== "hidden" && !element.closest('[aria-hidden="true"],[hidden]');
  const headingSelector = 'h1,h2,h3,h4,h5,[role="heading"]';
  const headings = Array.from(document.querySelectorAll(headingSelector)).filter(shown);
  const cameFromBank = /^https:\/\/(?:secure|online)\.bankofamerica\.com(?:\/|$)/i.test(document.referrer);
  const bankBrand = cameFromBank || headings.some(node => /\b(?:bankamerideals|bank of america)\b/i.test(label(node))) ||
    Array.from(document.querySelectorAll('img[alt], [role="img"][aria-label], header [aria-label]')).filter(shown)
      .some(node => /\b(?:bankamerideals|bank of america)\b/i.test(node.getAttribute("alt") || label(node))) ||
    /\b(?:bankamerideals|bank of america)\b/i.test(document.title);
  const dealsHeading = /^(?:(?:bank of america\s*[|·:]\s*)?(?:bankamerideals(?:\s*®)?|cash back deals|all deals|my activated deals|activated deals))(?:\s*\(\d+\))?$/i;
  const dealsRoot = headings.find(node => dealsHeading.test(label(node)));
  const bofaDealsPath = /(?:^|\/)(?:bankamerideals|cash-back-deals|cashbackdeals|deals)(?:[\/.]|$)/i.test(entry.pathname);
  if (!amex && ((!dealsRoot && !bofaDealsPath) ||
      (entry.hostname === "deals.merchant-rewards.com" && !bankBrand))) {
    return { error: instructions };
  }

  const offerListSelector = amex
    ? '[data-testid*="offer-list" i],[data-testid*="offers-list" i],[aria-label*="offers" i]'
    : '[data-testid*="deal-list" i],[data-testid*="deals-list" i],[aria-label*="deals" i]';
  const dealCardSelector = '[data-testid*="deal-card" i],[data-testid*="deal-tile" i],[data-testid*="dealcard" i],[data-testid*="dealtile" i],[class~="deal-card" i],[class~="deal-tile" i],[data-deal-id]';
  const rows = amex
    ? 'article,li,[data-testid*="offer-card" i],[data-testid*="offer-tile" i],[data-offer-id]'
    : 'article,li,' + dealCardSelector;
  const scope = amex ? document : dealsRoot?.closest('main,[role="main"]') ??
    document.querySelector('main,[role="main"]') ?? document;
  const controls = () => Array.from(scope.querySelectorAll('button, a, [role="button"]')).filter(shown);
  const offerControl = amex
    ? /^(?:add (?:this |the )?offer to (?:your )?card|add to (?:my )?card|added to (?:my )?card|view (?:offer )?details)(?:\b|$)/i
    : /^(?:activate(?: this)?(?: deal| offer)?|activated|add (?:this )?(?:deal|offer)|added to (?:my )?card|view (?:deal |offer )?details|see (?:deal |offer )?details|shop now)(?:\b|$)/i;
  const activatedControl = amex ? /^added to /i : /^(?:activated|added to (?:my )?card)(?:\b|$)/i;
  const activatedPanel = amex
    ? /^(?:added to (?:my )?card|enrolled(?: offers)?|added offers)(?:\s*\(\s*\d+\s*\))?$/i
    : /^(?:(?:my )?activated deals|active deals|added deals)(?:\s*\(\s*\d+\s*\))?$/i;
  const moreControl = amex
    ? /^(?:(?:show|load|view) more offers|next page of offers)(?:\s*\(\d+\))?$/i
    : /^(?:(?:show|load|view|see) more deals|next page of deals)(?:\s*\(\d+\))?$/i;
  const actionableLine = /\b(?:spend|earn|get|receive|save)\b.+(?:\$\s*\d|\d\s*%|\d[\d,]*\s+(?:(?:membership rewards|hilton honors)\s+)?(?:points|miles))/i;
  const bofaReward = /(?:^|\s)(?:up to\s+)?(?:\$\s*\d+(?:[.,]\d+)?|\d+(?:\.\d+)?\s*%)\s*(?:cash\s*)?(?:back|off)\b/i;
  const isTerms = text => actionableLine.test(text) || (!amex && bofaReward.test(text));
  const generalHeading = /^(?:(?:amex |available |added )?offers?(?: & benefits)?|view all|all offers|add to card|offer details|cash back deals|(?:my )?activated deals|bankamerideals|all deals|deal details)$/i;
  const fragments = new Map();
  const selectedCardScopes = [
    '[data-testid*="selected-card" i]', '[data-testid*="card-selector" i]',
    '[data-testid*="card-switcher" i]', '[data-testid*="account-switcher" i]',
    '[data-testid*="current-card" i]', '[data-testid*="cardselector" i]',
    '[data-testid*="carddropdown" i]', '[data-testid*="selectedcard" i]',
    '[aria-label^="Selected card" i]',
    '[aria-label^="Current card" i]', 'button[aria-label*="switch card" i]',
    'button[aria-label*="select a card" i]'
  ].join(",");
  const cardProducts = amex ? [
    [/hilton(?: honors)?.*aspire|aspire.*hilton/i, "hilton-aspire", "Hilton Honors Aspire"],
    [/hilton(?: honors)?.*surpass|surpass.*hilton/i, "hilton-surpass", "Hilton Honors Surpass"],
    [/hilton(?: honors)?.*business|business.*hilton/i, "hilton-business", "Hilton Honors Business"],
    [/hilton honors/i, "hilton-honors", "Hilton Honors American Express Card"],
    [/business.*platinum|platinum.*business/i, "business-platinum", "Business Platinum"],
    [/business.*gold|gold.*business/i, "amex-business-gold", "American Express Business Gold"],
    [/delta.*(?:reserve)|reserve.*delta/i, "amex-delta-reserve", "Delta SkyMiles Reserve"],
    [/delta.*platinum|platinum.*delta/i, "amex-delta-platinum", "Delta SkyMiles Platinum"],
    [/delta.*gold|gold.*delta/i, "amex-delta-gold", "Delta SkyMiles Gold"],
    [/delta.*blue|blue.*delta/i, "amex-delta-blue", "Delta SkyMiles Blue"],
    [/platinum(?: ®)?(?: card)?/i, "amex-platinum", "Platinum Card"],
    [/gold(?: ®)?(?: card)?/i, "amex-gold", "American Express Gold Card"],
    [/blue cash preferred/i, "amex-blue-cash-preferred", "Blue Cash Preferred"],
    [/blue cash everyday/i, "amex-blue-cash-everyday", "Blue Cash Everyday"],
    [/green(?: ®)? card/i, "amex-green", "American Express Green Card"]
  ] : [
    [/\bpremium rewards(?:®)?\s+elite\b/i, "bofa-premium-rewards-elite", "Premium Rewards Elite Credit Card"],
    [/\bpremium rewards\b/i, "bofa-premium-rewards", "Premium Rewards Credit Card"],
    [/\bcustomized cash rewards\b/i, "bofa-customized-cash-rewards", "Customized Cash Rewards Credit Card"],
    [/\bunlimited cash rewards\b/i, "bofa-unlimited-cash-rewards", "Unlimited Cash Rewards Credit Card"],
    [/\btravel rewards\b/i, "bofa-travel-rewards", "Travel Rewards Credit Card"],
    [/\batmos(?:™)?\s+rewards\s+summit\b/i, "bofa-atmos-summit", "Atmos Rewards Summit Visa Infinite"],
    [/\batmos(?:™)?\s+rewards\s+ascent\b/i, "bofa-atmos-ascent", "Atmos Rewards Ascent Visa Signature"]
  ];

  function selectedProduct() {
    const matches = new Map();
    const shared = /\b(?:all (?:eligible )?(?:cards|accounts)|multiple cards|credit and debit cards|selected cards)\b/i;
    for (const node of document.querySelectorAll(selectedCardScopes)) {
      if (!shown(node) || node.closest('[role="menu"], [role="listbox"]') ||
          node.querySelector('[role="menu"], [role="listbox"]')) continue;
      if (!amex && (!node.matches('button, [role="button"], [role="combobox"], [aria-label^="Selected card" i], [aria-label^="Current card" i]') ||
          node.getAttribute("aria-expanded") === "true")) continue;
      const labels = [label(node), clean(node.innerText, 150),
        ...Array.from(node.querySelectorAll('img[alt]')).filter(shown).map(image => clean(image.alt, 100))];
      if (!amex && labels.some(name => shared.test(name))) return null;
      for (const name of labels) {
        if (!name || name.length > 120 || shared.test(name) ||
            (amex && name.split(/hilton honors/ig).length > 2)) continue;
        const match = cardProducts.find(([pattern]) => pattern.test(name));
        if (match) matches.set(match[1], { id: match[1], name: match[2] });
      }
    }
    return matches.size === 1 ? matches.values().next().value : null;
  }
  const initialProduct = selectedProduct();
  const context = document.scrollingElement;
  const positions = new Map([[context, context.scrollTop]]);
  let scrollArea = context;

  function trackScroll(node) {
    for (let area = node.parentElement; area && area !== document.body; area = area.parentElement) {
      if (/(?:auto|scroll)/.test(getComputedStyle(area).overflowY) && area.scrollHeight > area.clientHeight + 5) {
        if (!positions.has(area)) positions.set(area, area.scrollTop);
        scrollArea = area;
        return;
      }
    }
  }
  const delay = ms => new Promise(resolve => setTimeout(resolve, ms));
  let exhausted = false;
  let moved = false;
  let more = null;

  function offerFrom(element, activated) {
    const lines = (element.innerText || "").split(/\n/).map(line => clean(line, 280)).filter(Boolean);
    const terms = lines.find(isTerms);
    if (!terms || lines.length > 35) return null;
    const photoTitle = !amex && element.matches(dealCardSelector) ?
      Array.from(element.querySelectorAll('img[alt]')).filter(shown)
        .map(img => clean(img.alt.replace(/(?:'s)?\s+logo$/i, ""), 100))
        .find(text => text && !/^(?:image|photo|logo|merchant|deal|offer|bank of america)$/i.test(text)) : null;
    const title = Array.from(element.querySelectorAll(headingSelector)).filter(shown)
      .map(heading => clean(heading.innerText, 100))
      .find(text => text && !isTerms(text) && !generalHeading.test(text)) ||
      lines.slice(0, lines.indexOf(terms)).find(text => !generalHeading.test(text) &&
        !offerControl.test(text) && !/^(?:new|featured|limited time|online|in store)$/i.test(text) &&
        !/^[\d$%., -]+$/.test(text) && text.length > 1) || photoTitle;
    if (!title) return null;
    const expires = [...new Set(Array.from(lines.join(" ").matchAll(deadlineLabel),
      match => match[1] + " " + match[2]))].slice(0, 4).join("\n");
    return { merchant: title, terms, expires, activated };
  }

  const addedPanelActive = () =>
    Array.from(scope.querySelectorAll('[aria-selected="true"], [aria-current="page"], [aria-pressed="true"]'))
      .some(element => shown(element) && activatedPanel.test(label(element)));
  function scan() {
    const added = addedPanelActive();
    const canTrackActivation = amex || Boolean(initialProduct);
    const matches = controls().filter(button => offerControl.test(label(button)) &&
      (amex || button.closest(rows)));
    const candidates = [];
    for (const button of matches) {
      const state = canTrackActivation && (added || activatedControl.test(label(button)));
      for (let node = button.parentElement, step = 0; node && step < 7; node = node.parentElement, step++) {
        // A page-level wrapper could contain offer rows and the account header.
        if (/^(MAIN|BODY|HTML|HEADER|NAV|FORM)$/.test(node.tagName)) break;
        const count = Array.from(node.querySelectorAll('button,a,[role="button"]'))
          .filter(other => offerControl.test(label(other)) && shown(other)).length;
        if (count > 3) break;
        const offer = offerFrom(node, state);
        if (offer) {
          trackScroll(node);
          candidates.push(offer);
          break;
        }
      }
    }
    for (const node of scope.querySelectorAll(rows)) {
      if (!shown(node) || node.querySelector('article,[data-offer-id],[data-deal-id]')) continue;
      const rowControls = Array.from(node.querySelectorAll('button,a,[role="button"]')).filter(shown);
      const recognized = rowControls.some(item => offerControl.test(label(item))) ||
        (!amex && node.matches(dealCardSelector));
      if (rowControls.length > 5 || (!added && !recognized)) continue;
      const offer = offerFrom(node, canTrackActivation && (added ||
        rowControls.some(item => activatedControl.test(label(item)))));
      if (offer) {
        trackScroll(node);
        candidates.push(offer);
      }
    }
    for (const offer of candidates) {
      const key = [offer.merchant, offer.terms].map(value => value.toLowerCase()).join("|");
      const previous = fragments.get(key);
      if (fragments.size >= 500 && !previous) continue;
      const expires = [...new Set([offer.expires, previous?.expires].filter(Boolean).join("\n").split("\n"))]
        .slice(0, 4).join("\n");
      fragments.set(key, { ...offer, expires,
        activated: offer.activated || Boolean(previous?.activated) });
    }
    more = controls().find(button => {
      if (button.disabled || button.getAttribute("aria-disabled") === "true") return false;
      if (button.tagName === "A" && button.hasAttribute("href") &&
          button.getAttribute("href") !== "#" && button.href !== entry.href) return false;
      if (moreControl.test(label(button))) return true;
      return fragments.size > 0 && /^(?:show|load|view) more$/i.test(label(button)) &&
        Boolean(button.closest(offerListSelector));
    });
  }

  let stable = 0;
  const deadline = performance.now() + 32_000;
  while (performance.now() < deadline && location.href === entry.href) {
    const previous = fragments.size;
    scan();
    const previousTop = scrollArea.scrollTop;
    if (fragments.size >= 500) break;
    if (more) {
      more.click();
      moved = true;
      await delay(560);
    } else {
      const bottom = scrollArea.scrollHeight - scrollArea.clientHeight;
      if (scrollArea.scrollTop < bottom - 4) {
        scrollArea.scrollBy({ top: Math.max(scrollArea.clientHeight * 0.8, 280), behavior: "instant" });
        moved = true;
        await delay(180);
      } else {
        await delay(400);
      }
    }
    stable = fragments.size === previous && scrollArea.scrollTop <= previousTop + 2 ? stable + 1 : 0;
    if (stable >= 5 && !more && scrollArea.scrollTop >= scrollArea.scrollHeight - scrollArea.clientHeight - 5) {
      exhausted = true;
      break;
    }
    if (stable >= 16) break;
  }
  if (location.href !== entry.href) return { error: `The ${bank} page changed during the scan. ${instructions}` };
  scan();
  if (moved) for (const [area, top] of positions) area.scrollTo({ top, behavior: "instant" });
  const finalProduct = selectedProduct();
  if (initialProduct?.id !== finalProduct?.id) {
    return { error: "The selected card changed during the scan. Scan one card at a time." };
  }
  return { issuer, offers: Array.from(fragments.values()), reachedEnd: exhausted, product: finalProduct };
}
