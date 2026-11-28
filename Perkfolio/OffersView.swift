import SwiftUI

enum OfferFilter: String, CaseIterable, Identifiable {
    case current, available, activated, endingSoon, redeemed, expired
    var id: Self { self }
    var title: String { self == .endingSoon ? "Ending soon" : rawValue.capitalized }

    func includes(_ offer: SavedOffer) -> Bool {
        switch self {
        case .current: offer.isCurrent
        case .available: offer.status == .available && !offer.isExpired()
        case .activated: offer.status == .activated && !offer.isExpired()
        case .endingSoon: offer.expiresWithin(14)
        case .redeemed: offer.status == .redeemed
        case .expired: offer.status != .redeemed && offer.isExpired()
        }
    }
}

struct OffersView: View {
    let cards: [CardProduct]
    let hasWalletCards: Bool
    let offers: [SavedOffer]
    let locationEnabled: Bool
    @Binding var showsNearbyOffers: Bool
    let chromeInboxCount: Int
    let chromeNotice: String?
    @Binding var filter: OfferFilter
    @Binding var editor: SavedOffer?
    let importFromChrome: () -> Void
    let addCard: () -> Void
    let requestLocation: () -> Void
    @State private var query = ""

    var body: some View {
        TimelineView(.everyMinute) { _ in offerList }
    }

    private var offerList: some View {
        List {
            Section {
                importPanel
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
            Section {
                Toggle("Nearby offer banners", systemImage: "location.circle", isOn: $showsNearbyOffers)
                if showsNearbyOffers && !locationEnabled {
                    Button("Allow location for offers", systemImage: "location", action: requestLocation)
                }
            } footer: {
                if showsNearbyOffers {
                    Text("See a card suggestion for matching offers while Perkfolio is open.")
                }
            }
            if !offers.isEmpty {
                Section {
                    Picker("Show", selection: $filter) {
                        ForEach(OfferFilter.allCases) { Text($0.title).tag($0) }
                    }
                    if groups.isEmpty {
                        Text(query.isEmpty ? "No \(filter.title.lowercased()) offers." : "No offers match your search.")
                            .foregroundStyle(.secondary)
                    }
                } footer: {
                    if filter == .current {
                        Text("Past deadlines move offers to Expired.")
                    }
                }
                ForEach(groups) { group in
                    Section(group.bank) {
                        ForEach(group.offers) { offer in
                            Button { editor = offer } label: {
                                OfferRow(offer: offer, card: cardsByID[offer.cardID]?.shortName)
                            }
                        }
                    }
                }
            }

        }
        .searchable(text: $query, prompt: "Merchant, offer, or card")
        .perkList()
        .navigationTitle("Offers")
    }

    private var importPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "laptopcomputer.and.iphone")
                .font(.title2.weight(.medium))
                .foregroundStyle(Theme.accent)
                .frame(width: 52, height: 52)
                .background(Theme.accentSurface, in: .rect(cornerRadius: 15))
                .accessibilityHidden(true)
            Text("Offers from your bank")
                .font(.system(.title2, design: .rounded, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Text("Scan your bank’s offers with the Perkfolio extension in desktop Chrome, then send them here.")
                .foregroundStyle(.secondary)
            if let chromeNotice {
                Text(chromeNotice).font(.subheadline.weight(.medium)).foregroundStyle(Theme.accent)
            }
            Button(chromeInboxCount > 0 ? "Review Chrome offers (\(chromeInboxCount))" : "Import from Chrome",
                   systemImage: "arrow.down.circle", action: importFromChrome)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            if !hasWalletCards {
                Button("Add a wallet card", systemImage: "plus", action: addCard)
                    .font(.subheadline.weight(.medium))
            }
        }
        .perkSurface(padding: 22)
    }

    private var cardsByID: [String: CardProduct] {
        Dictionary(cards.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private var groups: [BankOfferGroup] {
        let owners = cardsByID
        let matching = offers.filter { offer in
            let card = owners[offer.cardID]
            return filter.includes(offer) && SearchText.containsTerms(query, in:
                "\(offer.title) \(offer.merchant) \(offer.termsSummary) \(card?.name ?? "") \(card?.issuer ?? "") \(offer.source)")
        }
        return BankOfferGroup.group(matching, cards: cards)
    }

}

struct OfferRow: View {
    let offer: SavedOffer
    var card: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(offer.title).font(.headline)
                Spacer()
                Text(offer.isExpired() && offer.status != .redeemed ? "Expired" : offer.status.title)
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            Text([card, offer.termsSummary].compactMap { $0 }.joined(separator: " · "))
                .font(.subheadline).foregroundStyle(.secondary)
            if let savings = offer.actualSavings, offer.status == .redeemed {
                Text("\(money(savings)) credited").font(.caption).foregroundStyle(.green)
            } else if let deadline = offer.deadline {
                Text("\(deadline.label) \(deadline.date.formatted(date: .abbreviated, time: .omitted))")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(.primary)
    }
}

struct OfferEditor: View {
    let cards: [CardProduct]
    let save: (SavedOffer) -> Void
    let remove: (SavedOffer) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var offer: SavedOffer
    @State private var value: String
    @State private var minimum: String
    @State private var maximum: String
    @State private var savings: String
    @State private var removePrompt = false
    @State private var saving = false
    @State private var message: String?

    init(offer: SavedOffer, cards: [CardProduct],
         save: @escaping (SavedOffer) -> Void, remove: @escaping (SavedOffer) -> Void) {
        self.cards = cards
        self.save = save
        self.remove = remove
        _offer = State(initialValue: offer)
        _value = State(initialValue: offer.value > 0 ? offer.value.formatted(.number) : "")
        _minimum = State(initialValue: offer.minimumSpend?.formatted(.number) ?? "")
        _maximum = State(initialValue: offer.maxCredit?.formatted(.number) ?? "")
        _savings = State(initialValue: offer.actualSavings?.formatted(.number) ?? "")
    }

    private var valid: Bool {
        let limit = offer.kind == .percentage ? 100.0 : 100_000.0
        return !offer.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !offer.cardID.isEmpty
            && (offer.kind == .termsOnly || decimalInput(value).map { (0.01...limit).contains($0) } == true)
            && [minimum, maximum, savings].allSatisfy {
                $0.isEmpty || decimalInput($0).map { (0...100_000).contains($0) } == true
            }
    }

    var body: some View {
        Form {
            if let message {
                Section { Text(message).font(.footnote).foregroundStyle(.secondary) }
            }
            Section {
                Picker("Card", selection: $offer.cardID) {
                    if !cards.contains(where: { $0.id == offer.cardID }) {
                        Text("Previously saved card").tag(offer.cardID)
                    }
                    ForEach(cards) { Text($0.shortName).tag($0.id) }
                }
                TextField("Offer title", text: $offer.title)
                TextField("Merchant (optional)", text: $offer.merchant)
                Picker("Category", selection: $offer.category) {
                    Text("Any").tag(Optional<SpendCategory>.none)
                    ForEach(SpendCategory.allCases) { Text($0.title).tag(Optional($0)) }
                }
            } header: { Text("Offer") } footer: {
                Text("Add the merchant or category to include this offer in Best Card.")
            }
            Section("Terms") {
                Picker("Reward", selection: $offer.kind) {
                    ForEach(OfferValueKind.allCases) { Text($0.title).tag($0) }
                }
                if offer.kind != .termsOnly {
                    amountField(offer.kind == .amount ? "Credit ($)" : "Percent back", text: $value)
                    amountField("Minimum spend ($), optional", text: $minimum)
                    amountField("Credit limit ($), optional", text: $maximum)
                }
                TextField("Purchase restrictions or notes", text: $offer.details, axis: .vertical)
                Toggle("Has a use-by date", isOn: Binding(
                    get: { offer.expiresOn != nil },
                    set: { offer.expiresOn = $0 ? (offer.expiresOn ?? Date.now) : nil }))
                if offer.expiresOn != nil {
                    DatePicker("Use by", selection: Binding(get: { offer.expiresOn ?? .now },
                                                          set: { offer.expiresOn = $0 }), displayedComponents: .date)
                }
                if offer.status == .available {
                    Toggle("Has an activation deadline", isOn: Binding(
                        get: { offer.activateBy != nil },
                        set: { offer.activateBy = $0 ? (offer.activateBy ?? .now) : nil }))
                    if offer.activateBy != nil {
                        DatePicker("Activate by", selection: Binding(get: { offer.activateBy ?? .now },
                                                                    set: { offer.activateBy = $0 }), displayedComponents: .date)
                    }
                }
                if offer.deadline != nil && offer.status != .redeemed && !offer.isExpired() {
                    Toggle("Remind me the day before", isOn: $offer.remindBeforeExpiry)
                }
            }
            Section {
                Picker("Status", selection: $offer.status) {
                    ForEach(OfferState.allCases) { Text($0.title).tag($0) }
                }
                if offer.status == .redeemed {
                    amountField("Actual savings ($), optional", text: $savings)
                    DatePicker("Redeemed on", selection: Binding(get: { offer.redeemedOn ?? .now },
                                                                  set: { offer.redeemedOn = $0 }),
                               in: ...Date.now, displayedComponents: .date)
                }
            } header: { Text("Tracking") } footer: {
                Text("Activate the offer with the issuer first, then update its status here. Source: \(offer.source).")
            }
            Button("Delete offer", role: .destructive) { removePrompt = true }
        }
        .perkList()
        .navigationTitle("Offer details")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(saving) }
            ToolbarItem(placement: .confirmationAction) { Button("Save", action: commit).disabled(!valid || saving) }
        }
        .interactiveDismissDisabled(saving)
        .confirmationDialog("Delete this offer?", isPresented: $removePrompt, titleVisibility: .visible) {
            Button("Delete offer", role: .destructive) { remove(offer); dismiss() }
        }
    }

    private func amountField(_ label: String, text: Binding<String>) -> some View {
        TextField(label, text: text)
        #if os(iOS)
            .keyboardType(.decimalPad)
        #endif
    }

    private func commit() {
        guard valid else { return }
        var update = offer
        update.title = update.title.trimmingCharacters(in: .whitespacesAndNewlines)
        update.merchant = update.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        update.value = update.kind == .termsOnly ? 0 : decimalInput(value) ?? 0
        update.minimumSpend = decimalInput(minimum)
        update.maxCredit = decimalInput(maximum)
        update.actualSavings = update.status == .redeemed ? decimalInput(savings) : nil
        update.redeemedOn = update.status == .redeemed ? (update.redeemedOn ?? .now) : nil
        let reminderID = "offer-\(update.id)"
        guard update.remindBeforeExpiry, update.isCurrent, let deadline = update.deadline else {
            update.remindBeforeExpiry = false
            PerkNotifications.cancel(reminderID)
            save(update)
            dismiss()
            return
        }
        saving = true
        Task {
            defer { saving = false }
            do {
                try await PerkNotifications.deadline(deadline.date, daysBefore: 1, id: reminderID,
                                                     title: "\(deadline.label) tomorrow · \(update.title)", body: update.termsSummary)
                save(update)
                dismiss()
            } catch {
                message = error.localizedDescription + " Turn off the reminder to save the offer."
            }
        }
    }
}
