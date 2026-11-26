/* Executed in Chrome's isolated world after the user opens the extension. */
(async () => {
  const entry = new URL(location.href);
  const onOffers = entry.protocol === "https:" &&
    entry.hostname === "global.americanexpress.com" &&
    /^\/card-offers(?:\/|$)/i.test(entry.pathname);
  if (!onOffers || document.querySelector('form input[type="password"]')) {
    return { error: "Sign in to Amex and open Amex Offers → View All, then run the scan." };
  }

  const clean = (value, limit) => String(value || "")
    .replace(/(?:\d[ -]?){12,19}\d?/g, "[number removed]")
    .replace(/\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b/gi, "[email removed]")
    .replace(/\b(?:ending in|last four|last 4)\s*(?:digits\s*)?[:·-]?\s*\d{4}\b/gi, "")
    .replace(/\s+/g, " ").trim().slice(0, limit);
  const label = element => clean(element.getAttribute("aria-label") || element.innerText, 150);
  const shown = element => element.getClientRects().length > 0 &&
    getComputedStyle(element).visibility !== "hidden" && !element.closest('[aria-hidden="true"],[hidden]');
  const controls = () => Array.from(document.querySelectorAll('button, a, [role="button"]')).filter(shown);
  const offerControl = /^(?:add (?:this |the )?offer to (?:your )?card|add to (?:my )?card|added to (?:my )?card|view (?:offer )?details)(?:\b|$)/i;
  const actionableLine = /\b(?:spend|earn|get|receive|save)\b.+(?:\$\s*\d|\d\s*%|\d[\d,]*\s+(?:(?:membership rewards|hilton honors)\s+)?(?:points|miles))/i;
  const generalHeading = /^(?:(?:amex |available |added )?offers?(?: & benefits)?|view all|all offers|add to card|offer details)$/i;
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
  const cardProducts = [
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
  ];

  function selectedProduct() {
    const matches = new Map();
    for (const node of document.querySelectorAll(selectedCardScopes)) {
      if (!shown(node) || node.closest('[role="menu"], [role="listbox"]') ||
          node.querySelector('[role="menu"], [role="listbox"]')) continue;
      const labels = [label(node), clean(node.innerText, 150),
        ...Array.from(node.querySelectorAll('img[alt]')).filter(shown).map(image => clean(image.alt, 100))];
      for (const name of labels) {
        if (!name || name.length > 120 || name.split(/hilton honors/ig).length > 2) continue;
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
    const terms = lines.find(line => actionableLine.test(line));
    if (!terms || lines.length > 35) return null;
    const title = Array.from(element.querySelectorAll('h2,h3,h4,h5,[role="heading"]')).filter(shown)
      .map(heading => clean(heading.innerText, 100))
      .find(text => text && !actionableLine.test(text) && !generalHeading.test(text)) ||
      lines.slice(0, lines.indexOf(terms)).find(text => !generalHeading.test(text) &&
        !offerControl.test(text) && !/^(?:new|featured|limited time|online|in store)$/i.test(text) &&
        !/^[\d$%., -]+$/.test(text) && text.length > 1);
    if (!title) return null;
    const expires = lines.find(line => /^(?:expires?|ends?|valid (?:thru|through|until))\b.*\d/i.test(line));
    return { merchant: title, terms, expires: expires || "", activated };
  }

  const addedPanelActive = () => {
    return Array.from(document.querySelectorAll('[aria-selected="true"], [aria-current="page"], [aria-pressed="true"]'))
      .some(element => shown(element) && /^(?:added to (?:my )?card|enrolled(?: offers)?|added offers)(?:\s*\(\s*\d+\s*\))?$/i.test(label(element)));
  };
  function scan() {
    const added = addedPanelActive();
    const matches = controls().filter(button => offerControl.test(label(button)));
    const candidates = [];
    for (const button of matches) {
      const state = added || /^added to /i.test(label(button));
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
    for (const node of document.querySelectorAll('article,li,[data-testid*="offer-card" i],[data-testid*="offer-tile" i],[data-offer-id]')) {
      if (!shown(node) || node.querySelector('article,[data-offer-id]')) continue;
      const rowControls = Array.from(node.querySelectorAll('button,a,[role="button"]')).filter(shown);
      if (rowControls.length > 5 || (!added && !rowControls.some(item => offerControl.test(label(item))))) continue;
      const offer = offerFrom(node, added || rowControls.some(item => /^added to /i.test(label(item))));
      if (offer) candidates.push(offer);
    }
    for (const offer of candidates) {
      const key = [offer.merchant, offer.terms].map(value => value.toLowerCase()).join("|");
      const previous = fragments.get(key);
      if (fragments.size >= 500 && !previous) continue;
      fragments.set(key, { ...offer, expires: offer.expires || previous?.expires || "",
        activated: offer.activated || Boolean(previous?.activated) });
    }
    more = controls().find(button => {
      if (button.disabled || button.getAttribute("aria-disabled") === "true") return false;
      if (/^(?:(?:show|load|view) more offers|next page of offers)(?:\s*\(\d+\))?$/i.test(label(button))) return true;
      return fragments.size > 0 && /^(?:show|load|view) more$/i.test(label(button)) &&
        Boolean(button.closest('[data-testid*="offer-list" i],[data-testid*="offers-list" i],[aria-label*="offers" i]'));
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
  if (location.href !== entry.href) return { error: "The Amex page changed during the scan. Try again on View All." };
  scan();
  if (moved) for (const [area, top] of positions) area.scrollTo({ top, behavior: "instant" });
  const finalProduct = selectedProduct();
  if (initialProduct && finalProduct && initialProduct.id !== finalProduct.id) {
    return { error: "The selected card changed during the scan. Scan one card at a time." };
  }
  return { offers: Array.from(fragments.values()), reachedEnd: exhausted, product: finalProduct ?? initialProduct };
})();
