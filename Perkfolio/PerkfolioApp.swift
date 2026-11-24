import SwiftUI

@main
struct PerkfolioApp: App {
    private let catalog = try? CardCatalog.load()

    var body: some Scene {
        WindowGroup {
            if let catalog {
                WalletTabs(catalog: catalog)
                    .tint(Theme.accent)
            } else {
                ContentUnavailableView("Card catalog unavailable", systemImage: "exclamationmark.triangle")
            }
        }
    }
}

enum Theme {
    static let accent = Color(red: 0.20, green: 0.32, blue: 0.73)
    static let navy = Color(red: 0.07, green: 0.12, blue: 0.25)
    static let page = Color.primary.opacity(0.05)
}

struct WalletTabs: View {
    let catalog: CardCatalog
    @AppStorage("perkfolio.wallet.v1") private var savedWallet = Data()
    @AppStorage("perkfolio.chat.server") private var server = ""
    @Environment(\.scenePhase) private var scenePhase
    @State private var selection = 0
    @State private var addingCards = false

    private var wallet: Wallet { Wallet(stored: savedWallet) }
    private var walletCatalog: CardCatalog { catalog.including(wallet.customCards, issuerCards: wallet.issuerCards) }
    private var ownedCards: [CardProduct] { walletCatalog.cards.filter { wallet.cardIDs.contains($0.id) } }

    var body: some View {
        TabView(selection: $selection) {
            NavigationStack {
                walletScreen
                    .navigationTitle("Perkfolio")
                    .toolbar {
                        ToolbarItem(placement: .primaryAction) {
                            Button("Add card", systemImage: "plus") { addingCards = true }
                        }
                    }
            }
            .tabItem { Label("Wallet", systemImage: "creditcard") }
            .tag(0)

            NavigationStack {
                RewardsView(isActive: selection == 1 && scenePhase == .active, catalog: walletCatalog,
                            wallet: wallet, addCard: { addingCards = true }, saveValues: saveValues)
                    .navigationTitle("Best card")
            }
            .tabItem { Label("Best card", systemImage: "sparkle.magnifyingglass") }
            .tag(1)

            NavigationStack {
                CardChatView(wallet: wallet)
            }
            .tabItem { Label("Ask AI", systemImage: "sparkles") }
            .tag(2)
        }
        .sheet(isPresented: $addingCards) {
            NavigationStack {
                CardPicker(cards: walletCatalog.cards, selected: wallet.cardIDs, add: add, addCustom: saveCustom,
                           addIssuerCard: addIssuerCard)
            }
        }
    }

    private var walletScreen: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                walletSummary
                if !ownedCards.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Your cards").font(.title2.bold())
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 148), spacing: 14)], alignment: .leading, spacing: 18) {
                            ForEach(ownedCards) { card in
                                NavigationLink {
                                    CardDetails(card: card, isOwned: true, removeAndClose: true,
                                                custom: wallet.customCards.first { $0.id == card.id },
                                                editCustom: saveCustom, saveRefresh: saveIssuerCard) { remove(card) }
                                        .id(card.id)
                                } label: {
                                    cardTile(card)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Explore the catalog").font(.title2.bold())
                    ForEach(walletCatalog.cards.filter { !$0.isCustom }) { card in
                        NavigationLink {
                            CardDetails(card: card, isOwned: wallet.cardIDs.contains(card.id),
                                        saveRefresh: saveIssuerCard) {
                                if wallet.cardIDs.contains(card.id) { remove(card) } else { add(card) }
                            }
                        } label: {
                            HStack(spacing: 14) {
                                CardArtwork(card: card, thumbnail: true).frame(width: 62)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(card.name).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                                    Text(card.issuer).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            }
                            .padding(11)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.background, in: RoundedRectangle(cornerRadius: 15))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(18)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.page.opacity(0.55))
    }

    private var walletSummary: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Your rewards wallet", systemImage: "square.stack")
                .font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.78))
            Text(ownedCards.isEmpty ? "Get to know your cards." : "\(ownedCards.count) \(ownedCards.count == 1 ? "card" : "cards") in your wallet")
                .font(.system(.title, design: .serif, weight: .semibold))
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            Text(ownedCards.isEmpty ? "Add a card to see its benefits and compare rewards." : "See which card earns more on your next purchase.")
                .font(.subheadline).foregroundStyle(.white.opacity(0.82))
            Button(ownedCards.isEmpty ? "Add your first card" : "Compare my cards",
                   systemImage: ownedCards.isEmpty ? "plus" : "arrow.right") {
                if ownedCards.isEmpty { addingCards = true } else { selection = 1 }
            }
            .buttonStyle(.borderedProminent)
            .tint(.white)
            .foregroundStyle(Theme.navy)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(22)
        .background {
            RoundedRectangle(cornerRadius: 24)
                .fill(LinearGradient(colors: [Theme.navy, Theme.accent], startPoint: .topLeading, endPoint: .bottomTrailing))
        }
    }

    private func cardTile(_ card: CardProduct) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            CardArtwork(card: card)
            Text(card.shortName).font(.subheadline.weight(.semibold))
            Text(card.annualFeeLabel)
                .font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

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
        var updated = wallet
        updated.cardIDs.remove(card.id)
        persist(updated)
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
    let add: (CardProduct) -> Void
    let addCustom: (CustomCard) -> Void
    let addIssuerCard: (CardProduct) -> Void
    @State private var query = ""
    @State private var lookupTask: Task<Void, Never>?
    @State private var lastMessage: String?
    @State private var suggestions: [String] = []
    @State private var showConnection = false
    @AppStorage("perkfolio.chat.server") private var server = ""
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
            ForEach(matches) { card in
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

struct CardDetails: View {
    let card: CardProduct
    let isOwned: Bool
    var removeAndClose = false
    var custom: CustomCard? = nil
    var editCustom: ((CustomCard) -> Void)? = nil
    var saveRefresh: ((CardProduct) -> Void)? = nil
    let toggleWallet: () -> Void
    @State private var showRemove = false
    @State private var showEdit = false
    @State private var edited: CustomCard?
    @State private var refreshed: CardProduct?
    @State private var refreshing = false
    @State private var refreshMessage: String?
    @State private var showConnection = false
    @AppStorage("perkfolio.chat.server") private var server = ""
    @Environment(\.dismiss) private var dismiss

    private var currentCard: CardProduct { edited?.product ?? refreshed ?? card }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                CardArtwork(card: currentCard).frame(maxWidth: 410).frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 5) {
                    Text(currentCard.issuer).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                    Text(currentCard.name).font(.system(.largeTitle, design: .serif, weight: .semibold))
                    Text("\(currentCard.annualFeeLabel) · \(currentCard.program)")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 12) {
                    Text("Key benefits").font(.title2.bold())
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
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.background, in: RoundedRectangle(cornerRadius: 14))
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
            .padding(18)
            .frame(maxWidth: 650)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.page.opacity(0.55))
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
