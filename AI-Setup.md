# Perkfolio 0.4.1

Open the existing Perkfolio Xcode project and run it on your iPhone. Choose **Best Card**, then allow location while using the app. Perkfolio looks for a likely restaurant while that tab is active. Nearby choices appear if the location is ambiguous.

## Try Ask AI from your Mac

1. Connect your iPhone and Mac to the same trusted Wi-Fi network. Use the Debug build in Xcode.
2. Open **Start-Perkfolio-Chat.command** from this folder, or run `python3 server/chat_server.py --lan` in Terminal from this folder. Paste a fresh OpenAI API key into the hidden Terminal prompt.
3. In Perkfolio, open **Ask AI → Connection**. Enter the printed server address and pairing code. Allow local network access when iOS asks.
4. Add at least one card to your wallet and ask a question. Leave Terminal running while you test. If you restart the server, copy its new pairing code.

## Host the server on Render

Put the project folder in a Git repository you control, with `render.yaml` at the repository root. Connect that repository through **New → Blueprint** in Render and set `OPENAI_API_KEY` to a fresh key there. Render generates `PERKFOLIO_PAIRING_CODE`; get it from the service’s Environment settings. The app defaults to the hosted Perkfolio Render address. Enter the pairing code in **Ask AI → Connection** if your device is not paired yet. You can enter a different Render service URL there if you deploy your own copy. Render’s free service may take a while to wake up on the first request.

OpenAI receives the question, recent chat messages, selected card products, custom rewards rates, and point values. Custom benefit notes stay in the wallet on your iPhone. Restart an older local chat server or redeploy an older Render service after updating. Perkfolio does not attach GPS location to chat messages. The server has no conversation database and requests `store: false` from OpenAI. Local HTTP is for Debug builds on a trusted network. Use HTTPS for remote connections.

## Find and refresh card benefits

In **Wallet → +**, enter a U.S. card name and tap **Find official benefits**. The server searches approved issuer sites through OpenAI web search. A sourced match is saved in **Your cards**. Ambiguous names prompt you to choose a product. Open any card with an issuer listing and tap **Refresh from issuer** to check current public terms. Older saved terms remain visible if a refresh fails.

The lookup sends the product name to OpenAI. It covers public benefits, which can differ from your account terms. Personalized offers, credit usage, and account-specific eligibility require a separate import or issuer connection.
