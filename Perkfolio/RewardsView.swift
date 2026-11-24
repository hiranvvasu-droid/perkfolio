import SwiftUI

struct RewardsView: View {
    let isActive: Bool
    let catalog: CardCatalog
    let wallet: Wallet
    let addCard: () -> Void
    let saveValues: ([String: Double]) -> Void
    @State private var manualCategory: SpendCategory?
    @State private var selectedRestaurant: String?
    @State private var showValues = false
    @StateObject private var nearby = NearbyRestaurants()

    private var restaurant: Restaurant? {
        nearby.restaurants.first { $0.id == selectedRestaurant } ?? nearby.match
    }

    private var category: SpendCategory {
        manualCategory ?? restaurant?.category ?? .dining
    }

    private var estimates: [RewardEstimate] {
        catalog.rank(wallet: wallet.cardIDs, category: category, pointValues: wallet.pointValues)
    }

    private var unranked: [CardProduct] {
        catalog.cards.filter { wallet.cardIDs.contains($0.id) && $0.multiplier(for: category) == nil }
    }

    var body: some View {
        List {
            Section {
                Picker("Purchase category", selection: $manualCategory) {
                    Text("Automatic").tag(nil as SpendCategory?)
                    ForEach(SpendCategory.allCases) { category in
                        Text(category.title).tag(Optional(category))
                    }
                }
                if manualCategory == nil {
                    if let restaurant {
                        Label(restaurant.name, systemImage: "location.circle.fill")
                            .font(.headline)
                        if !restaurant.address.isEmpty {
                            Text(restaurant.address).font(.footnote).foregroundStyle(.secondary)
                        }
                        if restaurant.category == nil {
                            Text("Country couldn’t be verified. Results assume U.S. dining unless you choose a different category.")
                                .font(.footnote).foregroundStyle(.secondary)
                        } else {
                            Text(selectedRestaurant == nil ? "Likely venue based on your location." : "Selected nearby venue.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    } else if nearby.isSearching {
                        ProgressView("Detecting nearby restaurants…")
                    } else {
                        Text("Results assume U.S. dining until a restaurant is identified.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Where are you spending?")
            }

            Section {
                if let first = estimates.first {
                    let leaders = estimates.filter { $0.score == first.score }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(leaders.count == 1 ? "Highest estimated rewards" : "Tie for highest estimated rewards")
                            .font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
                        Text(leaders.map(\.card.shortName).joined(separator: ", "))
                            .font(.system(.title2, design: .serif, weight: .semibold))
                        Text("\(first.score, format: .number.precision(.fractionLength(0...2)))% estimated reward value")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                    ForEach(estimates) { estimate in
                        HStack(spacing: 12) {
                            CardArtwork(card: estimate.card, thumbnail: true).frame(width: 54)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(estimate.card.shortName).font(.subheadline.bold())
                                Text(estimate.card.isCashBack
                                     ? "\(estimate.multiplier, format: .number)% cash back"
                                     : "\(estimate.multiplier, format: .number)× at \(estimate.centsPerPoint, format: .number)¢ per point")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 6)
                            Text("\(estimate.score, format: .number.precision(.fractionLength(0...2)))%")
                                .font(.subheadline.weight(.semibold)).monospacedDigit()
                        }
                    }
                    if estimates.contains(where: { !$0.card.isCashBack }) {
                        Button("Edit point values", systemImage: "slider.horizontal.3") { showValues = true }
                    }
                } else if wallet.cardIDs.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Add a card to compare rewards.").font(.subheadline)
                        Button("Add a card", systemImage: "plus", action: addCard)
                    }
                    .padding(.vertical, 4)
                }
                if !unranked.isEmpty {
                    Text("Rewards rate missing for \(unranked.map(\.shortName).joined(separator: ", ")). Edit the card in Wallet to add it.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text(category.title)
            } footer: {
                Text("Estimates use adjustable point values and standard category rates. Merchant coding, rewards caps, fees, credits, and offers can change the result.")
            }

            if manualCategory == nil {
                Section {
                    if let message = nearby.message {
                        Text(message).font(.footnote).foregroundStyle(.secondary)
                    } else if nearby.match == nil && !nearby.restaurants.isEmpty {
                        Text("We couldn’t confidently identify one restaurant. You can pick a nearby result.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    ForEach(nearby.restaurants.prefix(5)) { item in
                        Button {
                            selectedRestaurant = item.id
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.name).foregroundStyle(.primary)
                                    if !item.address.isEmpty {
                                        Text(item.address).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if item.id == restaurant?.id {
                                    Image(systemName: "checkmark").accessibilityLabel("Current venue")
                                }
                            }
                        }
                    }
                    if nearby.message != nil {
                        Button("Retry location", systemImage: "location", action: nearby.refresh)
                    }
                } header: {
                    Text("Nearby dining")
                } footer: {
                    Text("Apple Maps uses your location while this tab is open. Recommendations depend on how the purchase is coded.")
                }
            }
        }
        .onChange(of: isActive && manualCategory == nil, initial: true) { _, track in
            if track { nearby.start() } else {
                nearby.stop()
                selectedRestaurant = nil
            }
        }
        .sheet(isPresented: $showValues) {
            NavigationStack {
                PointValuesView(estimates: estimates.filter { !$0.card.isCashBack }, saveValues: saveValues)
            }
        }
    }
}

struct PointValuesView: View {
    let estimates: [RewardEstimate]
    let saveValues: ([String: Double]) -> Void
    @State private var drafts: [String: Double] = [:]
    @Environment(\.dismiss) private var dismiss

    private var valid: Bool {
        drafts.values.allSatisfy { $0.isFinite && (0.01...100).contains($0) }
    }

    var body: some View {
        Form {
            Section {
                ForEach(estimates) { estimate in
                    LabeledContent(estimate.card.program) {
                        TextField("Cents per point", value: Binding(
                            get: { drafts[estimate.id, default: estimate.centsPerPoint] },
                            set: { drafts[estimate.id] = $0 }
                        ), format: .number)
                        .multilineTextAlignment(.trailing)
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif
                        .frame(minWidth: 54)
                    }
                }
            } footer: {
                Text("Enter an estimate in cents per point, from 0.01 to 100. Default values are illustrative.")
            }
        }
        .navigationTitle("Point values")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    saveValues(drafts)
                    dismiss()
                }.disabled(!valid)
            }
        }
    }
}
