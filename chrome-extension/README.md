# Perkfolio Offer Import for Chrome

In desktop Chrome, open `chrome://extensions`, turn on Developer mode, select **Load unpacked**, and choose this folder.

1. Sign in to your bank in Chrome.
   - **American Express** — Open **Amex Offers → View All** for the selected card. Scan **Added to Card** separately if you want those offers too.
   - **Bank of America** — Open **Rewards & Deals → Cash Back Deals → All Deals**. If the bank opens the deals site in a new tab, scan that tab. Scan **My Activated Deals** separately if needed.
   - **Other banks or credit unions** — Open the offers or deals list in a signed-in HTTPS tab.
2. Open **Perkfolio Offer Import** from Chrome's Extensions menu and choose **Scan this deals page**. Amex and Bank of America have dedicated readers. On other sites, the universal reader looks for visible offer names and terms and can scroll the list. Load separate pages yourself. If the automatic scan misses a layout, highlight the merchant names and their terms and choose **Scan selected offer text**.
3. On the iPhone, open **Offers → Import from Chrome → Create pairing code**. Copy that code into the extension, then choose **Send to iPhone**.
4. Tap **Receive offers** on the iPhone. Perkfolio preselects the card when a single product shown by the bank matches your wallet. For a shared Bank of America list or a universal scan, confirm eligibility in the bank portal and choose the card in Perkfolio. Review the batch and tap **Import**.

Pairing sessions last up to 30 minutes and may expire sooner if the relay restarts. Keep the iPhone import screen open until you receive the batch. If the relay is unavailable, select **Save offer file** in Chrome. AirDrop the JSON file or move it to iCloud Drive, then choose **Import offer file** on the iPhone. Only share the file with yourself, since it contains your offer summaries.

The extension reads offers on the active tab when you choose **Scan**. Universal scans rely on visible page content and may need the text-selection fallback. Universal imports stay available until you confirm activation. Activate offers directly with your issuer. The extension requires no bank password or session token. Browser transfers are encrypted before upload. Perkfolio stores offer summaries in your wallet after you approve the batch.
