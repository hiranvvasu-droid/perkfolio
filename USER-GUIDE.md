# Perkfolio user guide

## Start here

1. Open **Cards → +** and add the credit cards you carry. Search by the product name shown on your card or in your issuer’s app.
2. If you want place-based recommendations, choose **Allow While Using App** when your iPhone asks for location. To compare by category, you can choose a category yourself.
3. Open **Best Card** for your first comparison. Use **Offers → Import from Chrome** when you’re ready to bring in personalized offers.

If you still need to install the app, see [iPhone setup in the README](README.md#setup).

| Tab | Go here to |
| --- | --- |
| [Overview](#overview) | Check what’s ending soon, see your savings, and customize the dashboard. |
| [Best Card](#best-card) | Compare cards for a purchase, a spending category, or a nearby place. |
| [Offers](#offers) | Import bank offers, check deadlines, and record redemptions. |
| [Cards](#cards) | Add cards, read benefits, and track renewals and welcome bonuses. |
| [Ask AI](#ask-ai) | Ask a purchase question using the cards in your wallet. |

Tap the **magnifying glass** in the toolbar to search cards, current offers, spending categories, and Apple Maps places from any tab.

## Overview

- **See what needs attention.** Check **Ending soon** for offers with a deadline in the next 14 days, **Card renewals** for cards with a saved date, and **Chrome imports** for your latest import.
- **See what you saved.** **Recorded savings** totals the actual credits you entered. **Offer activity** shows a 28-day redemption chart and your redemption streak.
- **Find nearby options.** Turn on **AutoPilot** in **Quick actions** to find nearby places while the app is open. Use **Nearby places** for venue suggestions and **Offers near you** for matches to saved offers.
- **Make it yours.** Tap the **gear → Appearance** to choose **System**, **Light**, or **Dark**. Under **Dashboard sections**, turn individual sections on or off.

## Best Card

### Compare cards for a purchase

1. Open **Best Card**. Tap **Purchase category** to pick a category, or choose a venue under **Nearby places**. Use **Open nearby map** to choose a venue on the map, or use the main search to find a merchant by name.
2. Enter a **Purchase amount** to compare estimated returns in dollars. **Top pick** shows the highest-ranked card for the information you entered. An eligible activated offer can be included when Perkfolio has the reward and spend terms needed to calculate it.
3. If you previously picked a category or place, tap **Use current location** to return to automatic nearby suggestions. If Perkfolio can’t identify the place’s category, pick one yourself.

For a guided comparison, use **Overview → Find the best card → Compare my cards**. To change how much you value points, use **Best Card → Adjust point values**, enter cents per point, and save. When browsing categories, tap a **star** to add that category to **Favorite categories** on Overview.

### Show nearby offers and set arrival reminders

- **In-app banner.** In **Offers**, turn on **Nearby offer banners** and grant location access. When Perkfolio is open near a merchant with a matching current offer, a banner can suggest the card to use. Tap it to review the offer and check activation with the bank.
- **Reminder for a specific place.** In **Best Card**, choose a nearby place and tap **Remind me when I arrive**. Allow notifications when iOS asks. The reminder shows the card recommendation from when you set it. To remove it, use **Best Card → Manage arrival reminders**.

## Offers

### Import offers from Chrome

1. On your computer, install Perkfolio Offer Import using the [Chrome extension guide](chrome-extension/README.md).
2. On your iPhone, go to **Offers → Import from Chrome → Link iPhone to Chrome**. If you see **Set up Perkfolio connection**, enter the hosted connection details first. Then choose **Copy one-time link code** or **Share link code to your computer**.
3. In the Chrome toolbar, open Perkfolio, paste that one-time code, and select **Link iPhone**. This is the code generated on your iPhone for Chrome.
4. In desktop Chrome, sign in to your bank and go to its deals page. For American Express, open **Amex Offers → View All** for the card you want to scan. For Bank of America, go to **Rewards & Deals → Cash Back Deals** and switch to the deals tab.
5. Open Perkfolio in Chrome and select **Scan this deals page**. Expand the preview to check what Chrome found. If a layout is unfamiliar, highlight the merchant names and reward terms on the page and use **Scan selected offer text**.
6. Open Perkfolio on your iPhone. Linked Chrome sends scans automatically. A recognized card already in your wallet can import automatically. If you see **Review Chrome offers**, open the batch, use **Assign to** to choose the eligible card, and tap **Import [number] offers**.

To bring over a scan by file, choose **Save offer file** in Chrome and move the JSON file to your iPhone. In Perkfolio, use **Offers → Import from Chrome → Open a file from Chrome**. Keep your offer file and link code private. To unlink, use **Disconnect Chrome** on the iPhone and **Forget iPhone** in Chrome.

### Find, activate, and track an offer

1. Open **Offers** to browse offers grouped by bank, or search by merchant. To see the offers for one card, open **Cards → [your card] → Imported offers**.
2. Open an offer to review its terms, spending requirements, and purchase restrictions. If the issuer requires activation, activate it in the issuer’s app or website, then update **Status** to **Activated** in Perkfolio.
3. If the issuer shows a date, review or set **Activate by** or **Use by** in the offer’s details. When a deadline is set, **Remind me the day before** can schedule a notification. For a date shown only in an individual Bank of America deal’s terms, open that deal and scan it again in Chrome.
4. After redeeming an offer, set **Status → Redeemed**, enter the **Actual savings**, choose **Redeemed on**, and tap **Save**. Your recorded savings appear on Overview and on that card’s detail screen.

Use **Offers → Show** to switch between **Current**, **Available**, **Activated**, **Ending soon**, **Redeemed**, and **Expired**. An activation deadline applies while an offer is available. An activated offer follows its use-by date. An offer stays current through its applicable date, then moves to **Expired** and drops out of recommendations. You can open an expired offer from that filter or from the card’s **Expired offers** section.

## Cards

### Add or update a card

- **Pick from the catalog.** Go to **Cards → +**, search by product name, tap the matching card, and choose **Done**.
- **Look up a card.** In **Add cards**, enter the full U.S. product name and tap **Find official benefits**. Choose the exact product if several matches appear. Live lookup uses the same connection as Ask AI.
- **Add a custom card.** Go to **Cards → + → Add a custom card**. Enter the issuer and card name, then add any annual fee, category rewards, or benefit notes you want to track. Use **Edit card details** to update it later.
- **Check benefits.** Tap a card to see its annual fee, rewards program, category rates, issuer sources where available, and imported offers. For sourced cards, tap **Refresh from issuer** to check public terms again. Check your issuer for account-specific eligibility and terms.
- **Remove a card.** Open the card, scroll to **Remove from wallet**, and confirm **Remove card**.

### Track a renewal or welcome bonus

Open **Cards → [your card] → Track renewal and welcome bonus**. Turn on **Track a renewal date**, and optionally **Remind me a week before**. Enter the welcome reward, spend target, qualifying spend so far, and any deadline. Save and return to this screen to update your spend as you go.

## Ask AI

1. Open **Ask AI**. If asked to connect, tap **Pair AI chat** or the **Connection** gear. Enter the server address and pairing code provided by whoever runs the Perkfolio backend. See the [AI setup guide](AI-Setup.md) if you’re setting up your own service.
2. Type a question like “Which of my cards should I use for a hotel stay?” Add the merchant, amount, or how you plan to book if those details matter.
3. If you want the answer to consider saved personalized offers, turn on **Include relevant saved offers** in the toolbar menu. Perkfolio can then include relevant activated offers in the request. Use **New chat** to start over.

## Troubleshooting

| If you see this | Try this |
| --- | --- |
| Location is unavailable | Check **iPhone Settings → Privacy & Security → Location Services → Perkfolio → While Using the App**. Reopen **Best Card** and tap **Retry location** if shown. |
| Chrome finds few or no offers | Open the actual **Offers** or **Deals** page after signing in. Scan additional pages if the bank splits its offers across them. On an unfamiliar layout, use **Scan selected offer text**. |
| A batch doesn’t show on your iPhone | Open **Offers → Import from Chrome → Check now** if linked. Check for **Review Chrome offers** and add the eligible card if it’s missing from your wallet. If delivery is unavailable, use the offer-file option. |
| An offer is missing from the current list | Check the **Expired** and **Redeemed** filters. For a missing deadline, rescan where the issuer displays it or enter the date from the issuer’s terms. |
| Ask AI or live card lookup asks for a connection | Open **Ask AI → Connection** and check the server address and pairing code. You can still use the built-in catalog, saved card details, and local card comparisons. |
