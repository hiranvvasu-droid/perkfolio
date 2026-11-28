import SwiftUI
import CoreLocation
#if os(iOS)
import UIKit
#endif

@main
struct PerkfolioApp: App {
    private let catalog = try? CardCatalog.load()
    @AppStorage("perkfolio.appearance") private var appearance = AppAppearance.system

    init() { ChatConnection.prepareHostedConnection() }

    var body: some Scene {
        WindowGroup {
            if let catalog {
                WalletTabs(catalog: catalog, appearance: $appearance)
                    .tint(Theme.accent)
                    .preferredColorScheme(appearance.colorScheme)
            } else {
                ContentUnavailableView("Card catalog unavailable", systemImage: "exclamationmark.triangle")
            }
        }
    }
}

enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: Self { self }
    var label: String { rawValue.capitalized }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

enum Theme {
    static let accent = adaptive(light: 0x464D9F, dark: 0xB0BCFF)
    static let page = adaptive(light: 0xF7F6F2, dark: 0x15161F)
    static let surface = adaptive(light: 0xFFFEFC, dark: 0x21232F)
    static let accentSurface = adaptive(light: 0xECEEFA, dark: 0x303552)
    static let border = adaptive(light: 0xE7E4DC, dark: 0x373A49)
    static let navy = Color(red: 0.15, green: 0.18, blue: 0.35)
    static let hero = Color(red: 0.27, green: 0.30, blue: 0.58)
    static let pagePadding: CGFloat = 22
    static let sectionGap: CGFloat = 24

    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        #if os(iOS)
        Color(uiColor: UIColor { traits in
            let value = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: Double((value >> 16) & 255) / 255, green: Double((value >> 8) & 255) / 255,
                           blue: Double(value & 255) / 255, alpha: 1)
        })
        #else
        Color(red: Double((light >> 16) & 255) / 255, green: Double((light >> 8) & 255) / 255,
              blue: Double(light & 255) / 255)
        #endif
    }
}

extension View {
    func perkList() -> some View {
        self
            .listStyle(.insetGrouped)
            .listSectionSpacing(22)
            .environment(\.defaultMinListRowHeight, 58)
            .scrollContentBackground(.hidden)
            .background(Theme.page)
    }

    func perkSurface(padding inset: CGFloat = 20, radius: CGFloat = 22) -> some View {
        padding(inset)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: .rect(cornerRadius: radius))
            .overlay {
                RoundedRectangle(cornerRadius: radius).strokeBorder(Theme.border, lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }
}

struct WalletTabs: View {
    let catalog: CardCatalog
    @Binding var appearance: AppAppearance
    @AppStorage("perkfolio.wallet.v1") private var savedWallet = Data()
    @AppStorage(ChatConnection.serverPreference) private var server = ChatConnection.hostedServer
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @AppStorage("perkfolio.showsNearbyOffers") private var showsNearbyOffers = true
    @AppStorage("perkfolio.wallet.tools.v1") private var savedTools = Data()
    @StateObject private var nearby = NearbyPlaces()
    @State private var selection = 0
    @State private var sheet: Sheet?
    @State private var offerEditor: SavedOffer?
    @State private var chromeSession = BrowserOfferSync.savedSession()
    @State private var chromeInbox: [BrowserOfferSync.Transfer] = []
    @State private var chromeNotice: String?
    @State private var checkingChrome = false
    @AppStorage("perkfolio.chrome.receivedPackets") private var receivedChromePackets = ""
    @State private var dismissedNearbyOffers: [String: Date] = [:]
    @State private var offerFilter = OfferFilter.current
    @State private var category: SpendCategory?
    @State private var place: NearbyPlace?
    @State private var purchaseAmount = ""
    @State private var chatMessages: [ChatMessage] = []
    @State private var cardQuery = ""
    @Environment(\.dynamicTypeSize) private var typeSize
    #if DEBUG
    @State private var appliedWalletOverride = false
    #endif

    private enum Sheet: Identifiable {
        case add, browserOffers(cardID: String?), wizard, plan(CardProduct)
        var id: String {
            switch self {
            case .add: "add"
            case .browserOffers(let cardID): "browser-offers-\(cardID ?? "all")"
            case .wizard: "wizard"
            case .plan(let card): "plan-\(card.id)"
            }
        }
    }

    private var wallet: Wallet { Wallet(stored: savedWallet) }
    private var walletCatalog: CardCatalog { catalog.including(wallet.customCards, issuerCards: wallet.issuerCards) }
    private var ownedCards: [CardProduct] { walletCatalog.cards.filter { wallet.cardIDs.contains($0.id) } }
    private var toolState: WalletTools { WalletTools.load(savedTools) }
    private var walletTools: Binding<WalletTools> {
        Binding(get: { toolState }, set: { if let data = try? JSONEncoder().encode($0) { savedTools = data } })
    }
    private var shouldLocate: Bool {
        guard scenePhase == .active else { return false }
        if selection == 1 || toolState.autoPilot { return true }
        guard showsNearbyOffers, nearby.hasLocationPermission else { return false }
        let ownedIDs = wallet.cardIDs
        return toolState.offers.contains { ownedIDs.contains($0.cardID) && $0.isNearbyCandidate() }
    }

    private var nearbyOffer: NearbyOfferRecommendation? {
        guard scenePhase == .active, showsNearbyOffers, nearby.hasLocationPermission,
              sheet == nil, offerEditor == nil else { return nil }
        let now = Date.now
        let candidates = nearby.offerVenues.filter { (dismissedNearbyOffers[$0.id] ?? .distantPast) <= now }
        guard !candidates.isEmpty else { return nil }
        return NearbyOfferRecommendation.choose(venues: candidates, catalog: walletCatalog,
                                                wallet: wallet, offers: toolState.offers, now: now)
    }

    var body: some View {
        TabView(selection: $selection) {
            NavigationStack {
                WalletDashboard(catalog: walletCatalog, wallet: wallet, tools: walletTools,
                                appearance: $appearance, nearby: nearby, route: route)
                    .toolbar { searchButton }
            }
            .tabItem { Label("Overview", systemImage: "square.grid.2x2") }
            .tag(0)

            NavigationStack {
                RewardsView(catalog: walletCatalog, wallet: wallet, tools: walletTools, manualCategory: $category,
                            chosenPlace: $place, amount: $purchaseAmount, nearby: nearby, addCard: { sheet = .add }, saveValues: saveValues)
                    .toolbar { searchButton }
            }
            .tabItem { Label("Best Card", systemImage: "sparkle.magnifyingglass") }
            .tag(1)

            NavigationStack {
                OffersView(cards: walletCatalog.cards, hasWalletCards: !ownedCards.isEmpty, offers: toolState.offers,
                           locationEnabled: nearby.hasLocationPermission, showsNearbyOffers: $showsNearbyOffers,
                           chromeInboxCount: chromeInbox.count, chromeNotice: chromeNotice, filter: $offerFilter, editor: $offerEditor,
                           importFromChrome: { sheet = .browserOffers(cardID: nil) }, addCard: { sheet = .add },
                           requestLocation: enableOfferLocation)
                    .toolbar { searchButton }
            }
            .tabItem { Label("Offers", systemImage: "tag") }
            .badge(chromeInbox.count)
            .tag(2)

            NavigationStack {
                walletScreen
                    .navigationTitle("Your cards")
                    .toolbar {
                        searchButton
                        ToolbarItem(placement: .primaryAction) {
                            Button("Add cards", systemImage: "plus") { sheet = .add }
                        }
                    }
            }
            .tabItem { Label("Cards", systemImage: "creditcard") }
            .tag(3)

            NavigationStack {
                CardChatView(wallet: wallet, cards: ownedCards, offers: toolState.active, messages: $chatMessages)
                    .toolbar { searchButton }
            }
            .tabItem { Label("Ask AI", systemImage: "sparkles") }
            .tag(4)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if let nearbyOffer {
                NearbyOfferBanner(recommendation: nearbyOffer, open: {
                    dismissNearbyOffer(nearbyOffer.venue.id)
                    offerEditor = nearbyOffer.offer
                }, close: {
                    dismissNearbyOffer(nearbyOffer.venue.id)
                })
            }
        }
        #if DEBUG
        .onAppear(perform: applyWalletLaunchOverride)
        #endif
        .onChange(of: shouldLocate, initial: true) { _, enabled in
            if enabled { nearby.start() } else { nearby.stop() }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active else { return }
            nearby.requestLocationPermission()
            if chromeSession == nil { chromeSession = BrowserOfferSync.savedSession() }
        }
        .onChange(of: chromeSession?.id) { _, _ in
            chromeInbox = []
            chromeNotice = nil
        }
        .task(id: scenePhase == .active ? chromeSession?.id : nil) {
            guard scenePhase == .active, chromeSession != nil else { return }
            while !Task.isCancelled {
                _ = await refreshChromeInbox()
                do { try await Task.sleep(for: .seconds(12)) }
                catch { break }
            }
        }
        .sheet(item: $sheet) { current in
            switch current {
            case .add:
                NavigationStack { picker }
            case .browserOffers(let cardID):
                NavigationStack {
                    BrowserOfferImportView(cards: ownedCards, preferredCardID: cardID, session: $chromeSession,
                                           inbox: chromeInbox, refreshInbox: refreshChromeInbox, acknowledge: acceptChromePacket,
                                           commit: { importBrowserBatch($0, cardID: $1) }, viewOffers: { selection = 2 })
                }
            case .wizard:
                NavigationStack {
                    PurchaseWizard(initialCategory: category, amount: purchaseAmount) { next, amount in
                        category = next
                        place = nil
                        purchaseAmount = amount
                        selection = 1
                    }
                }
            case .plan(let card):
                NavigationStack {
                    CardPlanView(card: card, plan: toolState.plans[card.id] ?? CardPlan()) {
                        walletTools.wrappedValue.plans[card.id] = $0
                    }
                }
            }
        }
        .sheet(item: $offerEditor) { item in offerSheet(item) }
    }

    private func enableOfferLocation() {
        if nearby.authorizationStatus == .notDetermined {
            nearby.requestLocationPermission()
        } else {
            #if os(iOS)
            if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
            #endif
        }
    }

    private func dismissNearbyOffer(_ venueID: String) {
        let now = Date.now
        dismissedNearbyOffers = dismissedNearbyOffers.filter { $0.value > now }
        dismissedNearbyOffers[venueID] = now.addingTimeInterval(20 * 60)
    }

    private var searchButton: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            NavigationLink {
                WalletSearch(catalog: walletCatalog, wallet: wallet, offers: toolState.offers,
                             coordinate: nearby.coordinate, detail: cardDetails, route: route)
            } label: {
                Label("Search Perkfolio", systemImage: "magnifyingglass")
            }
        }
    }

    private var picker: some View {
        CardPicker(cards: walletCatalog.cards, selected: wallet.cardIDs, preferredIssuers: toolState.issuers,
                   add: add, addCustom: saveCustom, addIssuerCard: addIssuerCard)
    }

    private func offerSheet(_ item: SavedOffer) -> some View {
        NavigationStack {
            OfferEditor(offer: item, cards: ownedCards, save: saveOffer) { offer in
                PerkNotifications.cancel("offer-\(offer.id)")
                walletTools.wrappedValue.offers.removeAll { $0.id == offer.id }
            }
        }
    }

    private func importBrowserBatch(_ batch: BrowserOfferBatch, cardID: String,
                                    showCurrent: Bool = true) -> BrowserOfferBatch.ImportResult {
        guard let card = batch.eligibleCards(in: ownedCards).first(where: { $0.id == cardID }) else { return .init() }
        var updated = toolState
        let result = batch.merge(into: &updated.offers, cardID: cardID,
                                 trackActivation: batch.tracksActivation(for: cardID, in: ownedCards))
        let issuer = batch.issuer == .other ? Issuer.allCases.first { $0.matches(card.issuer) } ?? .other : batch.issuer
        if issuer != .other { updated.issuers.insert(issuer) }
        updated.lastChromeImportAt = .now
        walletTools.wrappedValue = updated
        if showCurrent { offerFilter = .current }
        return result
    }

    private func refreshChromeInbox() async -> String? {
        guard let chromeSession, !checkingChrome else { return nil }
        checkingChrome = true
        defer { checkingChrome = false }
        do {
            let transfers = try await BrowserOfferSync.receive(chromeSession)
            guard !Task.isCancelled, self.chromeSession?.id == chromeSession.id else { return nil }
            var review: [BrowserOfferSync.Transfer] = []
            var imported = BrowserOfferBatch.ImportResult()
            for transfer in transfers {
                if hasReceived(transfer.id) {
                    acknowledgeChromePacket(transfer.packet, session: chromeSession)
                } else if let card = transfer.batch.product?.match(in: ownedCards, issuer: transfer.batch.issuer) {
                    let result = importBrowserBatch(transfer.batch, cardID: card.id, showCurrent: false)
                    imported.added += result.added
                    imported.activated += result.activated
                    imported.datesUpdated += result.datesUpdated
                    acceptChromePacket(transfer.packet)
                } else {
                    review.append(transfer)
                }
            }
            chromeInbox = review
            if imported.added + imported.activated + imported.datesUpdated > 0 { chromeNotice = imported.summary }
            return transfers.isEmpty ? "No offers are waiting. Scans in linked Chrome send automatically." : chromeNotice
        } catch {
            return Task.isCancelled ? nil : error.localizedDescription
        }
    }

    private func hasReceived(_ packetID: String) -> Bool {
        receivedChromePackets.split(separator: ",").contains { $0 == packetID }
    }

    private func acceptChromePacket(_ packet: BrowserOfferSync.Packet) {
        guard let chromeSession else { return }
        if !hasReceived(packet.id) {
            let recent = receivedChromePackets.split(separator: ",").suffix(255).map(String.init)
            receivedChromePackets = (recent + [packet.id]).joined(separator: ",")
        }
        chromeInbox.removeAll { $0.id == packet.id }
        acknowledgeChromePacket(packet, session: chromeSession)
    }

    private func acknowledgeChromePacket(_ packet: BrowserOfferSync.Packet, session: BrowserOfferSync.Session) {
        Task { try? await BrowserOfferSync.acknowledge(session, packet: packet) }
    }

    private func saveOffer(_ item: SavedOffer) {
        var updated = toolState
        guard let index = updated.offers.firstIndex(where: { $0.id == item.id }) else { return }
        updated.offers[index] = item
        walletTools.wrappedValue = updated
    }

    private func route(_ route: WalletRoute) {
        switch route {
        case .addCards: sheet = .add
        case .importFromChrome: sheet = .browserOffers(cardID: nil)
        case .ai: selection = 4
        case .wizard: sheet = .wizard
        case .bestCard:
            category = nil
            place = nil
            selection = 1
        case .offers(let filter):
            offerFilter = filter
            selection = 2
        case .category(let selected):
            category = selected
            place = nil
            selection = 1
        case .place(let selected):
            place = selected
            category = nil
            selection = 1
        case .offer(let offer): offerEditor = offer
        case .plan(let card): sheet = .plan(card)
        }
    }

    private var walletScreen: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if ownedCards.isEmpty {
                    ContentUnavailableView {
                        Label("Your wallet is empty", systemImage: "creditcard")
                    } description: {
                        Text("Add a card to see its benefits and compare rewards.")
                    } actions: {
                        Button("Add a card") { sheet = .add }.buttonStyle(.borderedProminent)
                    }
                } else {
                    ForEach(filteredCards) { card in
                        NavigationLink { cardDetails(card) } label: { cardTile(card) }
                            .buttonStyle(.plain)
                    }
                    if filteredCards.isEmpty {
                        ContentUnavailableView.search(text: cardQuery)
                    }
                }
            }
            .padding(Theme.pagePadding)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.page)
        .searchable(text: $cardQuery, prompt: "Find a card in your wallet")
    }

    private var filteredCards: [CardProduct] {
        ownedCards.filter { SearchText.containsTerms(cardQuery, in: "\($0.issuer) \($0.name) \($0.shortName)") }
    }

    private func cardDetails(_ card: CardProduct) -> CardDetails {
        let hasCard = wallet.cardIDs.contains(card.id)
        return CardDetails(card: card, isOwned: hasCard, removeAndClose: hasCard,
                           custom: wallet.customCards.first { $0.id == card.id },
                           editCustom: saveCustom, saveRefresh: saveIssuerCard,
                           plan: toolState.plans[card.id],
                           cardOffers: toolState.offers.filter { $0.cardID == card.id }.sortedForDisplay(),
                           openPlan: { sheet = .plan(card) },
                           openOffer: { offerEditor = $0 },
                           importOffers: { sheet = .browserOffers(cardID: card.id) },
                           toggleWallet: {
                               if wallet.cardIDs.contains(card.id) { remove(card) } else { add(card) }
                           })
    }

    private func cardTile(_ card: CardProduct) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 16))
        return layout {
            CardArtwork(card: card, thumbnail: true)
                .frame(width: typeSize.isAccessibilitySize ? 150 : 108)
            VStack(alignment: .leading, spacing: 6) {
                Text(card.shortName).font(.headline)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(card.issuer).font(.subheadline).foregroundStyle(.secondary)
                Text(card.annualFeeLabel).font(.footnote).foregroundStyle(.secondary)
                if let renewal = toolState.plans[card.id]?.renewal {
                    Text("Renews \(renewal.formatted(date: .abbreviated, time: .omitted))")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !typeSize.isAccessibilitySize {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold)).foregroundStyle(Theme.accent)
                    .accessibilityHidden(true)
            }
        }
        .perkSurface(padding: 17)
        .accessibilityElement(children: .combine)
    }

    #if DEBUG
    private func applyWalletLaunchOverride() {
        let args = ProcessInfo.processInfo.arguments
        guard !appliedWalletOverride, let flag = args.firstIndex(of: "--replace-wallet-cards"),
              args.indices.contains(flag + 1) else { return }
        appliedWalletOverride = true
        let ids = Set(args[flag + 1].split(separator: ",").map(String.init))
        guard !ids.isEmpty, ids.isSubset(of: Set(walletCatalog.cards.map(\.id))) else { return }
        replaceWalletCards(with: ids)
        if let stored = UserDefaults.standard.data(forKey: "perkfolio.wallet.v1"),
           Wallet(stored: stored).cardIDs == ids {
            print("Perkfolio wallet verified with \(ids.count) selected cards: \(ids.sorted().joined(separator: ", ")).")
            fflush(nil)
        }
    }
    #endif

    private func add(_ card: CardProduct) {
        var updated = wallet
        let added = updated.cardIDs.insert(card.id).inserted
        persist(updated)
        guard added, card.source != nil, ChatConnection.isConfigured(server) else { return }
        let address = server
        Task {
            let result = try? await ChatConnection.lookup(address: address, name: "\(card.issuer) \(card.name)")
            guard var latest = result?.card, result?.status == "match", card.isSameProduct(as: latest),
                  wallet.cardIDs.contains(card.id) else { return }
            latest.id = card.id
            latest.shortName = card.shortName
            latest.defaultPointValue = card.defaultPointValue
            saveIssuerCard(latest)
        }
    }

    private func addIssuerCard(_ result: CardProduct) {
        var card = result
        if let known = walletCatalog.cards.first(where: { !$0.isCustom && $0.isSameProduct(as: result) }) {
            card.id = known.id
            card.shortName = known.shortName
            card.defaultPointValue = known.defaultPointValue
        }
        var updated = wallet
        storeIssuerCard(card, in: &updated)
        updated.cardIDs.insert(card.id)
        persist(updated)
    }

    private func saveIssuerCard(_ card: CardProduct) {
        var updated = wallet
        storeIssuerCard(card, in: &updated)
        persist(updated)
    }

    private func storeIssuerCard(_ card: CardProduct, in wallet: inout Wallet) {
        if let index = wallet.issuerCards.firstIndex(where: { $0.id == card.id }) {
            wallet.issuerCards[index] = card
        } else {
            wallet.issuerCards.append(card)
        }
    }

    private func saveCustom(_ card: CustomCard) {
        var updated = wallet
        if let index = updated.customCards.firstIndex(where: { $0.id == card.id }) {
            updated.customCards[index] = card
        } else {
            updated.customCards.append(card)
        }
        updated.cardIDs.insert(card.id)
        persist(updated)
    }

    private func remove(_ card: CardProduct) {
        replaceWalletCards(with: wallet.cardIDs.subtracting([card.id]))
    }

    private func replaceWalletCards(with ids: Set<String>) {
        var updated = wallet
        let removed = updated.cardIDs.subtracting(ids)
        updated.cardIDs = ids
        persist(updated)

        var tracking = toolState
        for id in removed {
            PerkNotifications.cancel("renewal-\(id)")
            tracking.plans[id]?.renewalReminder = false
        }
        for reminder in tracking.arrivalReminders where removed.contains(reminder.cardID) {
            PerkNotifications.cancel(reminder.id.uuidString)
        }
        tracking.arrivalReminders.removeAll { removed.contains($0.cardID) }
        for index in tracking.offers.indices where removed.contains(tracking.offers[index].cardID) {
            PerkNotifications.cancel("offer-\(tracking.offers[index].id)")
            tracking.offers[index].remindBeforeExpiry = false
        }
        walletTools.wrappedValue = tracking
    }

    private func saveValues(_ values: [String: Double]) {
        var updated = wallet
        for (id, value) in values where value.isFinite && (0.01...100).contains(value) {
            updated.pointValues[id] = value
        }
        persist(updated)
    }

    private func persist(_ updated: Wallet) {
        if let data = try? JSONEncoder().encode(updated) { savedWallet = data }
    }
}

struct CardPicker: View {
    let cards: [CardProduct]
    let selected: Set<String>
    let preferredIssuers: Set<Issuer>
    let add: (CardProduct) -> Void
    let addCustom: (CustomCard) -> Void
    let addIssuerCard: (CardProduct) -> Void
    @State private var query = ""
    @State private var lookupTask: Task<Void, Never>?
    @State private var lastMessage: String?
    @State private var suggestions: [String] = []
    @State private var showConnection = false
    @AppStorage(ChatConnection.serverPreference) private var server = ChatConnection.hostedServer
    @Environment(\.dismiss) private var dismiss

    private var queryName: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canSearch: Bool { (2...120).contains(queryName.count) }

    private var matches: [CardProduct] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = term.split(whereSeparator: \.isWhitespace).map(String.init)
        return cards.filter { card in
            let searchText = "\(card.issuer) \(card.name) \(card.shortName)"
                .replacingOccurrences(of: "American Express", with: "American Express Amex")
            return words.allSatisfy { searchText.localizedCaseInsensitiveContains($0) }
        }
    }

    private var groups: [(issuer: String, cards: [CardProduct])] {
        Dictionary(grouping: matches, by: \.issuer).map { ($0.key, $0.value) }.sorted { left, right in
            let preferred = preferredIssuers.contains { $0.matches(left.0) }
            let otherPreferred = preferredIssuers.contains { $0.matches(right.0) }
            return preferred == otherPreferred ? left.0 < right.0 : preferred
        }
    }

    var body: some View {
        List {
            if canSearch {
                Section {
                    Button("Find official benefits", systemImage: "magnifyingglass") { findCard(queryName) }
                        .disabled(lookupTask != nil)
                    if lookupTask != nil { ProgressView("Checking issuer sites…") }
                    if let lastMessage {
                        Text(lastMessage).font(.footnote).foregroundStyle(.secondary)
                    }
                    ForEach(suggestions, id: \.self) { suggestion in
                        Button(suggestion) { findCard(suggestion) }
                        .disabled(lookupTask != nil)
                    }
                } footer: {
                    Text("Look up a U.S. credit card by product name, such as Freedom Flex or Venture X.")
                }
            }
            NavigationLink {
                CustomCardEditor(suggestedName: matches.isEmpty ? query : "", save: addCustom)
            } label: {
                Label("Add a custom card", systemImage: "plus.rectangle.on.rectangle")
                    .font(.headline)
            }
            if matches.isEmpty {
                Text("No saved catalog match. Search official issuer sites or add the card manually.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(groups, id: \.issuer) { group in
                Section(group.issuer) {
                    ForEach(group.cards) { card in
                        Button {
                            add(card)
                        } label: {
                            HStack(spacing: 14) {
                                CardArtwork(card: card, thumbnail: true).frame(width: 63)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(card.name).font(.subheadline.bold()).foregroundStyle(.primary)
                                    Text(card.issuer).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: selected.contains(card.id) ? "checkmark.circle.fill" : "plus.circle")
                                    .font(.title3).foregroundStyle(Theme.accent)
                            }
                        }
                        .disabled(selected.contains(card.id))
                        .accessibilityHint(selected.contains(card.id) ? "Already in your wallet" : "Adds this card to your wallet")
                    }
                }
            }
        }
        .perkList()
        .searchable(text: $query, prompt: "Enter a card name")
        .onSubmit(of: .search) {
            let exact = matches.filter { card in
                [card.name, card.shortName, "\(card.issuer) \(card.name)", "\(card.issuer) \(card.shortName)"]
                    .contains { $0.localizedCaseInsensitiveCompare(queryName) == .orderedSame }
            }
            if exact.count == 1, let match = exact.first, !selected.contains(match.id) {
                add(match)
                dismiss()
            } else if canSearch {
                findCard(queryName)
            }
        }
        .onChange(of: query) { _, _ in
            lookupTask?.cancel()
            lookupTask = nil
            suggestions = []
            lastMessage = nil
        }
        .onDisappear { lookupTask?.cancel() }
        .sheet(isPresented: $showConnection) {
            NavigationStack { ChatSetupView(server: $server) }
        }
        .navigationTitle("Add cards")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
        }
    }

    private func findCard(_ name: String) {
        guard lookupTask == nil else { return }
        guard ChatConnection.isConfigured(server) else {
            showConnection = true
            return
        }
        lastMessage = nil
        suggestions = []
        lookupTask = Task {
            do {
                let result = try await ChatConnection.lookup(address: server, name: name)
                guard !Task.isCancelled else { return }
                if let card = result.card, result.status == "match" {
                    addIssuerCard(card)
                    dismiss()
                } else {
                    suggestions = result.choices
                    lastMessage = result.status == "ambiguous"
                        ? "More than one product matches. Choose a specific card."
                        : "No exact issuer listing found. Try the full card name or add it manually."
                }
            } catch {
                guard !Task.isCancelled else { return }
                lastMessage = error.localizedDescription
            }
            lookupTask = nil
        }
    }
}

private struct NearbyOfferBanner: View {
    let recommendation: NearbyOfferRecommendation
    let open: () -> Void
    let close: () -> Void

    var body: some View {
        let offer = recommendation.offer
        let card = recommendation.card.shortName
        HStack(alignment: .top, spacing: 5) {
            Button(action: open) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "mappin.circle.fill")
                        .font(.title3)
                        .foregroundStyle(Theme.accent)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(offer.status == .activated ? "Active offer nearby" : "Offer available nearby")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                        Text("Use \(card) at \(recommendation.venue.name)")
                            .font(.subheadline.bold())
                            .foregroundStyle(.primary)
                        if offer.status == .available {
                            Text("Check or activate with the issuer before paying.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Text(offer.termsSummary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .multilineTextAlignment(.leading)
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the saved offer and its terms")

            Button("Dismiss nearby offer", systemImage: "xmark", action: close)
                .labelStyle(.iconOnly)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 44, height: 44)
        }
        .perkSurface(padding: 13, radius: 18)
        .padding(.horizontal, 15)
        .padding(.vertical, 7)
        .background(Theme.page)
    }
}

struct CardDetails: View {
    let card: CardProduct
    let isOwned: Bool
    var removeAndClose = false
    var custom: CustomCard? = nil
    var editCustom: ((CustomCard) -> Void)? = nil
    var saveRefresh: ((CardProduct) -> Void)? = nil
    var plan: CardPlan?
    var cardOffers: [SavedOffer] = []
    var openPlan: (() -> Void)?
    var openOffer: ((SavedOffer) -> Void)?
    var importOffers: (() -> Void)?
    let toggleWallet: () -> Void
    @State private var showRemove = false
    @State private var showEdit = false
    @State private var edited: CustomCard?
    @State private var refreshed: CardProduct?
    @State private var refreshing = false
    @State private var refreshMessage: String?
    @State private var showConnection = false
    @AppStorage(ChatConnection.serverPreference) private var server = ChatConnection.hostedServer
    @Environment(\.dismiss) private var dismiss

    private var currentCard: CardProduct { edited?.product ?? refreshed ?? card }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                CardArtwork(card: currentCard).frame(maxWidth: 410).frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 10) {
                    Text(currentCard.issuer).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                    Text(currentCard.name).font(.system(.largeTitle, design: .serif, weight: .semibold))
                    Text("\(currentCard.annualFeeLabel) · \(currentCard.program)")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                if isOwned {
                    personalOffers
                }
                VStack(alignment: .leading, spacing: 16) {
                    Text("Card benefits").font(.title2.bold())
                    ForEach(currentCard.benefits) { benefit in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(benefit.title).font(.headline)
                            Text(benefit.detail).font(.subheadline).foregroundStyle(.secondary)
                            if let source = benefit.source {
                                Link(destination: source) {
                                    Label("Issuer source", systemImage: "arrow.up.right")
                                }.font(.footnote.weight(.semibold))
                            }
                        }
                        .perkSurface(padding: 18)
                    }
                    if let source = currentCard.source {
                        Link(destination: source) {
                            Label("See all benefits and terms at \(currentCard.issuer)", systemImage: "arrow.up.right.square")
                        }.font(.subheadline.weight(.semibold))
                        if let verified = currentCard.verified {
                            Text("Public U.S. product terms checked \(verified). Your account terms may differ.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if saveRefresh != nil {
                            Button("Refresh from issuer", systemImage: "arrow.clockwise", action: refresh)
                                .disabled(refreshing)
                            if refreshing { ProgressView("Checking current terms…") }
                            if let refreshMessage {
                                Text(refreshMessage).font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        if let sources = currentCard.rateSources, !sources.isEmpty {
                            ForEach(SpendCategory.allCases) { category in
                                if let url = sources[category.rawValue],
                                   let rate = currentCard.rates[category.rawValue] {
                                    VStack(alignment: .leading, spacing: 4) {
                                        LabeledContent(category.title, value: rate.formatted(.number)
                                                       + (currentCard.isCashBack ? "%" : "×"))
                                            .font(.subheadline)
                                        if let terms = currentCard.rateTerms?[category.rawValue], !terms.isEmpty {
                                            Text(terms).font(.caption).foregroundStyle(.secondary)
                                        }
                                        Link("Issuer rate terms", destination: url).font(.footnote)
                                    }
                                }
                            }
                        }
                    } else {
                        if currentCard.benefits.isEmpty {
                            Text("No benefit notes yet.").font(.subheadline).foregroundStyle(.secondary)
                        }
                        ForEach(SpendCategory.allCases) { category in
                            if let rate = currentCard.rates[category.rawValue] {
                                LabeledContent(category.title, value: rate.formatted(.number) + (currentCard.isCashBack ? "%" : "×"))
                                    .font(.subheadline)
                            }
                        }
                        if currentCard.rates.isEmpty {
                            Text("Add rewards rates to use this card in comparisons.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        if editCustom != nil {
                            Button("Edit card details", systemImage: "pencil") { showEdit = true }
                                .buttonStyle(.bordered)
                        }
                    }
                }
                if isOwned {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Card tracking").font(.title2.bold())
                        if let renewal = plan?.renewal {
                            LabeledContent("Annual renewal", value: renewal.formatted(date: .abbreviated, time: .omitted))
                        }
                        if let plan, let target = plan.welcomeTarget, target > 0 {
                            ProgressView(value: min(plan.amountSpent / target, 1)) {
                                Text("Welcome spend: \(money(plan.amountSpent)) of \(money(target))")
                            }
                        }
                        let savings = cardOffers.filter { $0.status == .redeemed }.compactMap(\.actualSavings).reduce(0, +)
                        LabeledContent("Recorded savings", value: money(savings))
                        if let openPlan {
                            Button("Track renewal and welcome bonus", systemImage: "calendar", action: openPlan)
                        }
                    }
                    .perkSurface()
                }
                if isOwned {
                    Button("Remove from wallet", role: .destructive) { showRemove = true }
                        .confirmationDialog("Remove this card?", isPresented: $showRemove, titleVisibility: .visible) {
                            Button("Remove card", role: .destructive) {
                                toggleWallet()
                                if removeAndClose { dismiss() }
                            }
                        }
                } else {
                    Button("Add to wallet", systemImage: "plus", action: toggleWallet)
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding(Theme.pagePadding)
            .frame(maxWidth: 650)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.page)
        .sheet(isPresented: $showConnection) {
            NavigationStack { ChatSetupView(server: $server) }
        }
        .sheet(isPresented: $showEdit) {
            if let editable = edited ?? custom {
                NavigationStack {
                    CustomCardEditor(existing: editable) { updated in
                        edited = updated
                        editCustom?(updated)
                    }
                }
            }
        }
    }

    private var personalOffers: some View {
        let current = cardOffers.filter(\.isCurrent)
        let imported = current.filter { $0.browserImportID != nil }
        let other = current.filter { $0.browserImportID == nil }
        let expired = cardOffers.filter { $0.status != .redeemed && $0.isExpired() }
        let redeemed = cardOffers.filter { $0.status == .redeemed }
        return VStack(alignment: .leading, spacing: 14) {
            Text("Imported offers").font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            if imported.isEmpty {
                Text("Current Chrome offers for this card will appear here.")
                    .foregroundStyle(.secondary)
            }
            if let importOffers {
                Button("Import from Chrome", systemImage: "laptopcomputer", action: importOffers)
                    .buttonStyle(.bordered)
            }
            if let openOffer {
                ForEach(imported) { offer in
                    Button { openOffer(offer) } label: { OfferRow(offer: offer) }
                }
                if !other.isEmpty {
                    Text("Other saved offers").font(.headline).accessibilityAddTraits(.isHeader)
                    ForEach(other) { offer in
                        Button { openOffer(offer) } label: { OfferRow(offer: offer) }
                    }
                }
                if !expired.isEmpty {
                    DisclosureGroup("Expired offers (\(expired.count))") {
                        ForEach(expired) { offer in
                            Button { openOffer(offer) } label: { OfferRow(offer: offer) }
                        }
                    }
                }
                if !redeemed.isEmpty {
                    DisclosureGroup("Redeemed offers (\(redeemed.count))") {
                        ForEach(redeemed) { offer in
                            Button { openOffer(offer) } label: { OfferRow(offer: offer) }
                        }
                    }
                }
            }
        }
        .perkSurface()
    }

    private func refresh() {
        guard !refreshing else { return }
        guard ChatConnection.isConfigured(server) else {
            showConnection = true
            return
        }
        let previous = currentCard
        refreshing = true
        refreshMessage = nil
        Task {
            defer { refreshing = false }
            do {
                let result = try await ChatConnection.lookup(address: server, name: "\(previous.issuer) \(previous.name)")
                guard var latest = result.card, result.status == "match", previous.isSameProduct(as: latest) else {
                    refreshMessage = "No exact match for this product. The last checked terms are still shown."
                    return
                }
                latest.id = previous.id
                latest.shortName = previous.shortName
                latest.defaultPointValue = previous.defaultPointValue
                refreshed = latest
                saveRefresh?(latest)
            } catch {
                refreshMessage = error.localizedDescription
            }
        }
    }
}

struct CardArtwork: View {
    let card: CardProduct
    var thumbnail = false

    private var style: (Color, Color, String) {
        switch card.id {
        case "sapphire": (Color(red: 0.05, green: 0.15, blue: 0.30), Color(red: 0.18, green: 0.40, blue: 0.69), "diamond")
        case "business-platinum": (Color(red: 0.24, green: 0.29, blue: 0.35), Color(red: 0.53, green: 0.58, blue: 0.62), "building.columns")
        case "hilton-honors": (Color(red: 0.08, green: 0.24, blue: 0.37), Color(red: 0.25, green: 0.47, blue: 0.65), "building.2")
        case "bofa-premium-rewards-elite": (Color(red: 0.08, green: 0.09, blue: 0.12), Color(red: 0.27, green: 0.28, blue: 0.33), "sparkle")
        case "hilton-aspire": (Color(red: 0.16, green: 0.11, blue: 0.30), Color(red: 0.39, green: 0.29, blue: 0.60), "moon.stars")
        case "southwest-priority": (Color(red: 0.08, green: 0.13, blue: 0.41), Color(red: 0.26, green: 0.39, blue: 0.81), "airplane")
        case "amex-gold": (Color(red: 0.37, green: 0.23, blue: 0.10), Color(red: 0.66, green: 0.50, blue: 0.20), "sun.max")
        case "freedom-unlimited": (Color(red: 0.06, green: 0.25, blue: 0.44), Color(red: 0.14, green: 0.47, blue: 0.56), "waveform.path")
        case "citi-double-cash": (Color(red: 0.07, green: 0.29, blue: 0.22), Color(red: 0.21, green: 0.49, blue: 0.38), "percent")
        case "venture-x": (Color(red: 0.14, green: 0.22, blue: 0.31), Color(red: 0.35, green: 0.42, blue: 0.48), "globe.americas")
        default: (Color(red: 0.19, green: 0.23, blue: 0.33), Color(red: 0.40, green: 0.35, blue: 0.58), "creditcard")
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: [style.0, style.1], startPoint: .topLeading, endPoint: .bottomTrailing)
                ForEach(0..<3) { index in
                    let scale = 0.52 + CGFloat(index) * 0.15
                    Circle()
                        .strokeBorder(.white.opacity(0.14), lineWidth: 1)
                        .frame(width: width * scale, height: width * scale)
                        .position(x: width * 0.84, y: height * 0.78)
                }
                VStack(alignment: .leading, spacing: 3) {
                    if !thumbnail {
                        Text(card.issuer.uppercased())
                            .font(.system(size: max(9, width * 0.05), weight: .semibold))
                            .tracking(1)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Spacer()
                        Text(card.shortName)
                            .font(.system(size: max(12, width * 0.085), weight: .semibold, design: .serif))
                            .lineLimit(2)
                            .minimumScaleFactor(0.75)
                    }
                }
                .padding(width * 0.09)
                Image(systemName: style.2)
                    .font(.system(size: max(12, width * (thumbnail ? 0.25 : 0.20)), weight: .light))
                    .position(x: width * (thumbnail ? 0.5 : 0.78), y: height * (thumbnail ? 0.5 : 0.42))
            }
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: thumbnail ? 6 : 14))
        }
        .aspectRatio(1.60, contentMode: .fit)
        .accessibilityHidden(true)
    }
}
