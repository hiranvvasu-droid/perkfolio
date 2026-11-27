# Perkfolio

Perkfolio is a native iPhone app for comparing the credit cards in your wallet and tracking their offers and benefits. Open `Perkfolio.xcodeproj` in Xcode, select your development team, and run it on an iPhone with iOS 17 or later.

## Import bank offers from Chrome

Use the [Chrome extension setup guide](chrome-extension/README.md) to export offers from your bank’s signed-in deals page. Amex and Bank of America have dedicated readers. Universal scanning and selected-text import are available for other banks and credit unions. The iPhone app preselects the matching card when a dedicated reader identifies one product. Choose the card for other imports. Start in the **Offers** tab and tap **Import from Chrome**. Follow the in-app steps to pair, receive, and review the batch.

The relay keeps encrypted batches in memory for up to 30 minutes. Browser imports also work with a JSON file transferred directly to the iPhone. Imported offer summaries stay in the wallet and can be reviewed alongside other saved offers.

## Nearby offers

Enable **Nearby offer banners** under **Offers** and allow location access. While Perkfolio is open, a banner can suggest a wallet card when Apple Maps finds a nearby business with a matching saved offer. Tap the banner to review the terms or confirm activation with the issuer. Offers are grouped by bank and appear under **Imported offers** on the assigned card.

## Ask AI and live public card details

[Configure the hosted or local chat service](AI-Setup.md). In **Cards → Add by name**, search for a product to see its public issuer terms. Ask AI is available in its own tab and uses your wallet products and point values.
