# Perkfolio

Perkfolio is a native iPhone app for comparing the credit cards in your wallet and tracking their offers and benefits. Open `Perkfolio.xcodeproj` in Xcode, select your development team, and run it on an iPhone with iOS 17 or later.

## Import Amex Offers from Chrome

Use the [Chrome extension setup guide](chrome-extension/README.md) to export a whole batch of offers from the card selected in the Amex portal. The iPhone app preselects your matching wallet card when it recognizes the product. In **Offers → Import from Chrome**, review the batch and confirm the import.

The relay keeps encrypted batches in memory for up to 30 minutes. Browser imports also work with a JSON file transferred directly to the iPhone. Imported offer summaries stay in the wallet and can be reviewed alongside other saved offers.

## Ask AI and live public card details

[Configure the hosted or local chat service](AI-Setup.md). In **Cards → Add by name**, search for a product to see its public issuer terms. Ask AI is available in its own tab and uses your wallet products and point values.
