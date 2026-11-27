# Perkfolio

Perkfolio is a native iPhone app for comparing the credit cards in your wallet and tracking their offers and benefits. Open `Perkfolio.xcodeproj` in Xcode, select your development team, and run it on an iPhone with iOS 17 or later.

## Import bank offers from Chrome

Use the [Chrome extension setup guide](chrome-extension/README.md) to link your iPhone once in **Offers → Import from Chrome**. Later scans send automatically. The app receives them while open and assigns offers when it recognizes a single matching card. Confirm a card for account-wide offers.

Chrome can retry encrypted batches for up to 24 hours. The relay holds encrypted packets temporarily. A Chrome-exported offer file can also be transferred directly and opened on the iPhone.

## Nearby offers

Enable **Nearby offer banners** under **Offers** and allow location access. While Perkfolio is open, a banner can suggest a wallet card when Apple Maps finds a nearby business with a matching saved offer. Tap the banner to review the terms or confirm activation with the issuer. Offers are grouped by bank and appear under **Imported offers** on the assigned card.

## Ask AI and live public card details

[Configure the hosted or local chat service](AI-Setup.md). In **Cards → Add by name**, search for a product to see its public issuer terms. Ask AI is available in its own tab and uses your wallet products and point values.
