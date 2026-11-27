import SwiftUI

enum WalletRoute {
    case addCards, importFromChrome, ai, wizard, bestCard, offers(OfferFilter), category(SpendCategory), place(NearbyPlace)
    case offer(SavedOffer), plan(CardProduct)
}

struct WalletDashboard: View {
    let catalog: CardCatalog
    let wallet: Wallet
    @Binding var tools: WalletTools
    @Binding var appearance: AppAppearance
    @Environment(\.dynamicTypeSize) private var typeSize
    @ObservedObject var nearby: NearbyPlaces
    let route: (WalletRoute) -> Void
    @State private var showSettings = false

    private var owned: [CardProduct] { catalog.cards.filter { wallet.cardIDs.contains($0.id) } }
    private var soon: [SavedOffer] {
        tools.offers.filter { $0.expiresWithin(14) }.sorted { ($0.expiresOn ?? .distantFuture) < ($1.expiresOn ?? .distantFuture) }
    }
    private var renewals: [(card: CardProduct, date: Date)] {
        owned.compactMap { card in tools.plans[card.id]?.renewal.map { (card, $0) } }
            .sorted { $0.date < $1.date }
    }
    private var nearbyOffers: [SavedOffer] {
        let venues = nearby.offerVenues
        guard !venues.isEmpty else { return [] }
        return tools.offers.filter { offer in
            wallet.cardIDs.contains(offer.cardID) && offer.isNearbyCandidate()
                && venues.contains { offer.matchesNearby(merchant: $0.name, category: $0.category) }
        }.sortedForDisplay()
    }
    private var featured: [CardProduct] {
        let publicCards = catalog.cards.filter { $0.source != nil && !$0.isCustom }
        return Array((publicCards.filter { !wallet.cardIDs.contains($0.id) } + publicCards.filter {
            wallet.cardIDs.contains($0.id)
        }).prefix(4))
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.sectionGap) {
                ForEach(DashboardSection.allCases.filter { !tools.hiddenSections.contains($0) }) { item in
                    content(item)
                }
                if tools.hiddenSections.count == DashboardSection.allCases.count {
                    ContentUnavailableView("Dashboard is empty", systemImage: "square.grid.2x2",
                                           description: Text("Choose which sections to show in Settings."))
                }
            }
            .padding(Theme.pagePadding)
            .frame(maxWidth: 660)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.page)
        .navigationTitle("Perkfolio")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Settings", systemImage: "gearshape") { showSettings = true }
            }
        }
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                List {
                    Section("Appearance") {
                        Picker("Appearance", selection: $appearance) {
                            ForEach(AppAppearance.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    }
                    Section("Dashboard sections") {
                        ForEach(DashboardSection.allCases) { section in
                            Toggle(section.title, isOn: Binding(get: { !tools.hiddenSections.contains(section) }, set: {
                                if $0 { tools.hiddenSections.remove(section) } else { tools.hiddenSections.insert(section) }
                            }))
                        }
                    }
                }
                .perkList()
                .navigationTitle("Settings")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { showSettings = false } }
                }
            }
        }
    }

    @ViewBuilder private func content(_ section: DashboardSection) -> some View {
        switch section {
        case .summary:
            walletSummary
        case .quickActions:
            panel(section.title) {
                action("Ask AI", "sparkles", .ai)
                action("Find the best card", "sparkle.magnifyingglass", .wizard)
                Toggle(isOn: $tools.autoPilot) {
                    Label("AutoPilot", systemImage: "location.circle")
                }
                .tint(Theme.accent)
                .frame(minHeight: 44)
                if tools.autoPilot {
                    Text("Finds nearby places while the app is open.")
                        .font(.caption).foregroundStyle(.secondary)
                    if let error = nearby.message { Text(error).font(.caption).foregroundStyle(.secondary) }
                }
            }
        case .chromeImports:
            panel(section.title) {
                action("Import offers from Chrome", "laptopcomputer", .importFromChrome)
                if let latest = tools.latestChromeImport {
                    LabeledContent("Last import", value: latest.formatted(date: .abbreviated, time: .omitted))
                } else {
                    Text("Send personalized offers from your bank’s deals page using the Perkfolio extension.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
        case .activity:
            panel(section.title) {
                LabeledContent("Redemption streak", value: "\(tools.streak()) days")
                OfferActivity(offers: tools.redeemed)
            }
        case .savings:
            panel(section.title) {
                LabeledContent("Total credited", value: money(tools.creditedSavings))
                action("Redeemed offers", "checkmark.seal", .offers(.redeemed))
            }
        case .nearby:
            panel(section.title) {
                if let place = nearby.match {
                    let best = place.category.flatMap {
                        catalog.rank(wallet: wallet.cardIDs, category: $0, pointValues: wallet.pointValues).first
                    }
                    action(best.map { "\(place.name) · \($0.card.shortName)" } ?? place.name, "location.fill", .place(place))
                }
                ForEach(nearby.places.filter { $0.id != nearby.match?.id }.prefix(3)) { place in
                    action(place.name, place.category?.icon ?? "mappin", .place(place))
                }
                action("Compare nearby places", "map", .bestCard)
            }
        case .favorites:
            panel(section.title) {
                if tools.favorites.isEmpty {
                    Text("Star a category in Best Card to keep it handy.").foregroundStyle(.secondary)
                }
                ForEach(SpendCategory.allCases.filter { tools.favorites.contains($0) }) { category in
                    action(category.title, category.icon, .category(category))
                }
            }
        case .discover:
            panel(section.title) {
                ForEach(featured) { card in
                    if let source = card.source {
                        Link(destination: source) {
                            LabeledContent {
                                Image(systemName: "arrow.up.right").font(.caption)
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(card.name)
                                    Text(card.issuer).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
        case .renewals:
            panel(section.title) {
                if renewals.isEmpty { Text("Set a renewal date from one of your cards.").foregroundStyle(.secondary) }
                ForEach(renewals, id: \.card.id) { item in
                    Button { route(.plan(item.card)) } label: {
                        LabeledContent(item.card.shortName, value: item.date.formatted(date: .abbreviated, time: .omitted))
                    }
                }
            }
        case .matching:
            panel(section.title) {
                if nearbyOffers.isEmpty { Text("No saved offers match a nearby business.").foregroundStyle(.secondary) }
                ForEach(nearbyOffers.prefix(4)) { offer in offerLink(offer) }
            }
        case .expiring:
            panel(section.title) {
                if soon.isEmpty { Text("No saved offers ending in the next 14 days.").foregroundStyle(.secondary) }
                ForEach(soon.prefix(4)) { offer in offerLink(offer) }
                if !soon.isEmpty { action("View ending soon", "calendar", .offers(.endingSoon)) }
            }
        }
    }

    private var walletSummary: some View {
        let metrics = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 18))
        return VStack(alignment: .leading, spacing: 22) {
            Label("Wallet at a glance", systemImage: "creditcard.fill")
                .font(.system(.title2, design: .rounded, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            metrics {
                metric(owned.count.formatted(), owned.count == 1 ? "Card" : "Cards")
                metric(tools.active.filter { wallet.cardIDs.contains($0.cardID) }.count.formatted(), "Active offers")
                metric(money(tools.creditedSavings), "Saved")
            }
            if owned.isEmpty {
                Button("Add your first card", systemImage: "plus") { route(.addCards) }
                    .buttonStyle(.bordered)
                    .tint(.white)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.white)
        .background(LinearGradient(colors: [Theme.navy, Theme.hero], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: .rect(cornerRadius: 27))
    }

    private func panel<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.system(.title3, design: .rounded, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .perkSurface()
    }

    private func action(_ title: String, _ icon: String, _ destination: WalletRoute) -> some View {
        Button { route(destination) } label: {
            HStack(spacing: 13) {
                Image(systemName: icon).font(.body.weight(.medium))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 39, height: 39)
                    .background(Theme.accentSurface, in: .rect(cornerRadius: 13))
                    .accessibilityHidden(true)
                Text(title).font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                Spacer(minLength: 10)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func metric(_ value: String, _ title: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(value).font(.system(.title2, design: .rounded, weight: .bold))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(title).font(.caption).foregroundStyle(.white.opacity(0.88))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func offerLink(_ offer: SavedOffer) -> some View {
        Button { route(.offer(offer)) } label: {
            OfferRow(offer: offer, card: owned.first { $0.id == offer.cardID }?.shortName)
        }
    }
}

private struct OfferActivity: View {
    let offers: [SavedOffer]

    var body: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let days = (-27...0).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        let activity = Dictionary(grouping: offers.compactMap(\.redeemedOn), by: { calendar.startOfDay(for: $0) })
        VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 7), spacing: 5) {
                ForEach(days, id: \.self) { day in
                    let count = activity[day, default: []].count
                    RoundedRectangle(cornerRadius: 3)
                        .fill(count == 0 ? Color.secondary.opacity(0.15) : Theme.accent)
                        .frame(height: 15)
                        .accessibilityLabel(day.formatted(date: .abbreviated, time: .omitted))
                        .accessibilityValue("\(count) redemptions")
                }
            }
            Text("Redemptions in the past 28 days").font(.footnote).foregroundStyle(.secondary)
        }
    }
}
