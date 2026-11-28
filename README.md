# Perkfolio

Perkfolio is a native iPhone app that compares the credit cards in your wallet, tracks card benefits, and imports your personalized bank offers through a desktop Chrome extension.

See the [user guide](USER-GUIDE.md) for step-by-step navigation and troubleshooting.

## iPhone app

### Wallet and card benefits

- Add, search, and remove cards in **Your Cards**. Choose from the built-in U.S. card catalog, search for a card by product name, or add a custom card with an annual fee, category rewards, and benefit notes. The app saves your wallet and tracking data on the iPhone.
- See card illustrations, annual fees, rewards programs, category earn rates, public benefits, and personalized offers assigned to each card. Sourced cards show issuer links, available rate terms, and the date the public terms were checked.
- Use **Refresh from issuer** to check public terms again. Card lookup uses OpenAI web search on approved issuer sites, asks you to choose when a name is ambiguous, and preserves the last saved terms if a refresh fails.
- Track a card’s annual renewal and set an optional reminder one week ahead. Record a welcome bonus, its spending target and deadline, and your qualifying spend to see progress.

### Best Card and nearby places

- Compare wallet cards by spending category, a place from Apple Maps, or your current location. **Best Card** ranks points, miles, and cash back using adjustable point values and displays the top pick and the estimated return for each card.
- Enter a purchase amount to see estimated rewards in dollars. When the terms are known, Perkfolio can include one matching activated offer per card and account for minimum spend and credit caps.
- Browse the nearby map, choose a merchant manually, save favorite spending categories, or open the purchase wizard to start a comparison.
- Perkfolio requests **While Using the App** location permission when it opens and iOS is awaiting a choice. **AutoPilot** finds nearby places while the app is open. **Nearby offer banners** can suggest a card when Perkfolio finds a nearby merchant with a matching current offer.
- Set and manage optional arrival notifications for places you pick. The reminder gives the card suggestion recorded when you set it. Open Perkfolio to check the current offers and rewards.

### Personalized offers and savings

- In **Offers**, browse imported offers by bank or search by merchant, offer, or card. Each card detail page also shows the offers assigned to that card.
- Filter offers by **Current**, **Available**, **Activated**, **Ending soon**, **Redeemed**, or **Expired**. Review the issuer’s terms, edit the saved offer, change its status, and record actual credited savings. Activate offers directly with the issuer.
- Track **Activate by** and **Use by** separately when the issuer shows those dates. An activated offer follows its use-by date. Past deadlines move offers to **Expired** and remove them from current recommendations. Offers with no readable date stay current unless their status changes. Set an optional reminder one day before the applicable deadline.
- Review credited savings, redemption history, a 28-day redemption chart, and redemption streaks in **Overview**.

### Dashboard, search, and Ask AI

- Choose light, dark, or system appearance. Configure which dashboard sections appear, including wallet summary, shortcuts, imports, nearby places and offers, favorite categories, issuer links, renewals, and offers ending soon.
- Search across cards, current offers, spending categories, and Apple Maps places.
- Ask purchase questions in **Ask AI**. The chat uses the cards in your wallet, saved rates and point values. Turn on **Include relevant saved offers** to let it include activated offer terms that match the question. The hosted or local AI service requires a connection code. See the [AI and card lookup setup guide](AI-Setup.md).

## Desktop Chrome extension

- After signing in to your bank in Chrome, start a scan from its active deals page and preview the merchants, reward terms, and deadlines the extension recognizes. American Express Offers and Bank of America Cash Back Deals have dedicated scanners. Other issuers use a general scanner, with **Scan selected offer text** available for unfamiliar layouts.
- Scan recognized offer lists and pagination, including the Bank of America partner portal’s deal carousels. If a Bank of America deadline appears only on an individual deal page, open that page and scan it there.
- After setting up the hosted Perkfolio connection, link Chrome to your iPhone once in **Offers → Import from Chrome**. Subsequent scans send encrypted batches automatically. Chrome can queue and retry delivery for up to 24 hours, and the iPhone checks for batches while Perkfolio is open.
- When the scan identifies a matching product already in your wallet, Perkfolio imports the offers to that card. Account-wide or ambiguous batches go to **Review Chrome offers** for card selection. Rescanning can add newly visible dates or update recognized activation status on existing offers.
- Export an offer file from the Chrome preview and import it through **Open a file from Chrome** to transfer a batch without the relay. The exported JSON contains the scanned offer details.

## Setup

- **iPhone.** Open `Perkfolio.xcodeproj` in Xcode, select your own signing team under **Signing & Capabilities**, and run it on an iPhone with iOS 17 or later and Developer Mode enabled.
- **Chrome.** Use desktop Chrome 116 or later. Load the `chrome-extension` folder from **Chrome Extensions → Developer mode → Load unpacked**. Follow the [extension guide](chrome-extension/README.md) to scan, link, or transfer a file.
- **Backend.** The Python service supports OpenAI chat and public card lookup. The hosted service also relays encrypted Chrome offer batches temporarily. See the [connection, local development, and Render setup guide](AI-Setup.md).
