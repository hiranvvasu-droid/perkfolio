import MapKit
import SwiftUI

struct RewardsView: View {
    let catalog: CardCatalog
    let wallet: Wallet
    @Binding var tools: WalletTools
    @Binding var manualCategory: SpendCategory?
    @Binding var chosenPlace: NearbyPlace?
    @Binding var amount: String
    @ObservedObject var nearby: NearbyPlaces
    let addCard: () -> Void
    let saveValues: ([String: Double]) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showMap = false
    @State private var showCategories = false
    @State private var showValues = false
    @State private var showReminders = false
    @State private var notice: String?
    @State private var schedulingReminder = false

    private var place: NearbyPlace? { chosenPlace ?? (manualCategory == nil ? nearby.match : nil) }
    private var category: SpendCategory { manualCategory ?? place?.category ?? (place == nil ? .dining : .everyday) }
    private var spend: Double? { decimalInput(amount).flatMap { (0.01...1_000_000).contains($0) ? $0 : nil } }

    private var estimates: [RewardEstimate] {
        catalog.rank(wallet: wallet.cardIDs, category: category, pointValues: wallet.pointValues)
    }

    private var recommendations: [SpendRecommendation] {
        SpendRecommendation.compare(estimates, offers: tools.offers, merchant: place?.name ?? "",
                                    category: category, spend: spend)
    }

    var body: some View {
        List {
            chooseSection
            recommendationsSection
            nearbySection
        }
        .perkList()
        .navigationTitle("Best card")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Categories", systemImage: "list.bullet") { showCategories = true }
            }
        }
        .sheet(isPresented: $showCategories) {
            NavigationStack {
                CategoryBrowser(catalog: catalog, wallet: wallet, favorites: $tools.favorites) { selected in
                    chosenPlace = place
                    manualCategory = selected
                    showCategories = false
                }
            }
        }
        .sheet(isPresented: $showMap) {
            NavigationStack {
                NearbyMap(nearby: nearby) { selected in
                    choose(selected)
                    showMap = false
                }
            }
        }
        .sheet(isPresented: $showReminders) {
            NavigationStack {
                List {
                    ForEach(tools.arrivalReminders) { reminder in
                        HStack {
                            Text(reminder.name)
                            Spacer()
                            Button("Remove", systemImage: "bell.slash") {
                                removeReminder(reminder)
                            }
                            .labelStyle(.iconOnly)
                        }
                    }
                    if tools.arrivalReminders.isEmpty {
                        Text("No arrival reminders. Choose a place to set one.").foregroundStyle(.secondary)
                    }
                }
                .perkList()
                .navigationTitle("Arrival reminders")
                .toolbar { Button("Done") { showReminders = false } }
            }
        }
        .sheet(isPresented: $showValues) {
            NavigationStack {
                PointValuesView(estimates: estimates.filter { !$0.card.isCashBack }, saveValues: saveValues)
            }
        }
    }

    private var chooseSection: some View {
        Section {
            Button {
                showCategories = true
            } label: {
                LabeledContent("Purchase category", value: manualCategory?.title ?? "Automatic")
            }
            if chosenPlace != nil || manualCategory != nil {
                Button("Use current location", systemImage: "location") {
                    chosenPlace = nil
                    manualCategory = nil
                    nearby.refresh()
                }
            }
            if let place {
                VStack(alignment: .leading, spacing: 4) {
                    Label(place.name, systemImage: "mappin.circle.fill").font(.headline)
                    if !place.address.isEmpty { Text(place.address).font(.caption).foregroundStyle(.secondary) }
                    if place.category == nil && manualCategory == nil {
                        Text("Category is unknown. Select a category to refine the estimate.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            TextField("Purchase amount ($), optional", text: $amount)
            #if os(iOS)
                .keyboardType(.decimalPad)
            #endif
        } header: {
            Text("Purchase")
        } footer: {
            Text("Enter the amount to compare eligible activated credits with your usual rewards.")
        }
    }

    private var recommendationsSection: some View {
        Section {
            if let first = recommendations.first {
                VStack(alignment: .leading, spacing: 9) {
                    Label("Top pick", systemImage: "sparkles")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                    Text(recommendations.filter {
                        $0.total == first.total && $0.estimate.score == first.estimate.score
                    }.map(\.estimate.card.shortName).joined(separator: ", "))
                    .font(.system(.title2, design: .rounded, weight: .semibold))
                }
                .padding(.vertical, 13)
                .listRowBackground(Theme.accentSurface)
                ForEach(recommendations) { item in
                    let layout = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                        : AnyLayout(HStackLayout(alignment: .center, spacing: 14))
                    layout {
                        CardArtwork(card: item.estimate.card, thumbnail: true).frame(width: 55)
                        VStack(alignment: .leading, spacing: 7) {
                            Text(item.estimate.card.shortName).font(.subheadline.bold())
                            Text(item.estimate.card.isCashBack
                                 ? "\(item.estimate.multiplier, format: .number)% cash back"
                                 : "\(item.estimate.multiplier, format: .number)× points or miles")
                                .font(.caption).foregroundStyle(.secondary)
                            if let terms = item.estimate.card.rateTerms?[category.rawValue]
                                ?? category.fallback.flatMap({ item.estimate.card.rateTerms?[$0.rawValue] }), !terms.isEmpty {
                                Text(terms).font(.caption).foregroundStyle(.secondary)
                            }
                            if let offer = item.potentialOffer {
                                Text(item.extra.map { "+\(money($0)) saved offer" } ?? offer.termsSummary + " if eligible")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
                        Text(item.spend == nil ? item.estimate.score.formatted(.number.precision(.fractionLength(0...2))) + "%" : money(item.total))
                            .font(.subheadline.monospacedDigit().weight(.semibold))
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .padding(.vertical, 8)
                }
                if estimates.contains(where: { !$0.card.isCashBack }) {
                    Button("Adjust point values", systemImage: "slider.horizontal.3") { showValues = true }
                }
            } else {
                Text(wallet.cardIDs.isEmpty ? "Add a card to compare rewards." : "Your cards have no saved rates for this category.")
                    .foregroundStyle(.secondary)
                if wallet.cardIDs.isEmpty { Button("Add a card", action: addCard) }
            }
        } header: {
            Text(category.title)
        } footer: {
            Text("One matching activated offer is counted per card. Check issuer terms, purchase channel, merchant coding, caps, and offer eligibility.")
        }
    }

    private var nearbySection: some View {
        Section {
            Button("Open nearby map", systemImage: "map") { showMap = true }
            Button("Manage arrival reminders", systemImage: "bell") { showReminders = true }
            if nearby.isSearching && nearby.places.isEmpty { ProgressView("Finding nearby places…") }
            if let error = nearby.message {
                Text(error).font(.footnote).foregroundStyle(.secondary)
                Button("Retry location", action: nearby.refresh)
            }
            ForEach(nearby.places.prefix(8)) { item in
                Button { choose(item) } label: {
                    LabeledContent {
                        if place?.id == item.id { Image(systemName: "checkmark") }
                    } label: {
                        Label(item.name, systemImage: item.category?.icon ?? "mappin")
                    }
                }
            }
            if let place, let best = recommendations.first {
                if let reminder = tools.arrivalReminders.first(where: { $0.placeID == place.id }) {
                    Button("Remove arrival reminder", systemImage: "bell.slash") {
                        removeReminder(reminder)
                    }
                } else {
                    Button("Remind me when I arrive", systemImage: "bell") {
                        schedule(place, card: best.estimate.card)
                    }
                    .disabled(schedulingReminder || tools.arrivalReminders.count >= 15)
                }
            }
            if let notice { Text(notice).font(.footnote).foregroundStyle(.secondary) }
        } header: {
            Text("Nearby places")
        } footer: {
            Text("Apple Maps identifies nearby venues. Arrival reminders are scheduled only for places you choose.")
        }
    }

    private func removeReminder(_ reminder: ArrivalReminder) {
        PerkNotifications.cancel(reminder.id.uuidString)
        tools.arrivalReminders.removeAll { $0.id == reminder.id }
    }

    private func choose(_ place: NearbyPlace) {
        chosenPlace = place
        manualCategory = nil
        notice = nil
    }

    private func schedule(_ place: NearbyPlace, card: CardProduct) {
        let reminder = ArrivalReminder(placeID: place.id, name: place.name, cardID: card.id)
        schedulingReminder = true
        Task {
            defer { schedulingReminder = false }
            do {
                try await PerkNotifications.arrival(reminder, at: place.coordinate, card: card.shortName)
                tools.arrivalReminders.append(reminder)
                notice = "Arrival reminder saved."
            } catch { notice = error.localizedDescription }
        }
    }
}

struct CategoryBrowser: View {
    let catalog: CardCatalog
    let wallet: Wallet
    @Binding var favorites: Set<SpendCategory>
    let choose: (SpendCategory) -> Void
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss

    private var categories: [SpendCategory] {
        SpendCategory.allCases.filter { SearchText.containsTerms(query, in: $0.title) }
            .sorted { (favorites.contains($0) ? 0 : 1, $0.title) < (favorites.contains($1) ? 0 : 1, $1.title) }
    }

    var body: some View {
        List(categories) { category in
            let pick = catalog.rank(wallet: wallet.cardIDs, category: category, pointValues: wallet.pointValues).first
            HStack {
                Button { choose(category) } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(category.title)
                            if let pick { Text(pick.card.shortName).font(.caption).foregroundStyle(.secondary) }
                        }
                    } icon: {
                        Image(systemName: category.icon)
                    }
                }
                Spacer(minLength: 8)
                Button(favorites.contains(category) ? "Unfavorite" : "Favorite",
                       systemImage: favorites.contains(category) ? "star.fill" : "star") {
                    if favorites.contains(category) { favorites.remove(category) } else { favorites.insert(category) }
                }.labelStyle(.iconOnly).buttonStyle(.borderless)
            }
        }
        .searchable(text: $query, prompt: "Find a spending category")
        .navigationTitle("Compare by category")
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
    }
}

struct NearbyMap: View {
    @ObservedObject var nearby: NearbyPlaces
    let choose: (NearbyPlace) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var position: MapCameraPosition = .automatic
    @State private var selected: String?

    var body: some View {
        Map(position: $position, selection: $selected) {
            UserAnnotation()
            ForEach(nearby.places.prefix(30)) { place in
                Marker(place.name, systemImage: place.category?.icon ?? "mappin", coordinate: place.coordinate).tag(place.id)
            }
        }
        .mapControls { MapUserLocationButton(); MapCompass() }
        .onAppear { centerMap() }
        .onChange(of: nearby.places.count) { old, _ in if old == 0 { centerMap() } }
        .safeAreaInset(edge: .bottom) {
            if let place = nearby.places.first(where: { $0.id == selected }) {
                Button {
                    choose(place)
                } label: {
                    Label("Compare cards for \(place.name)", systemImage: place.category?.icon ?? "mappin")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).padding(14).background(.regularMaterial)
            } else if nearby.places.isEmpty {
                Text(nearby.message ?? "Looking for nearby places…").padding(12).background(.regularMaterial)
            }
        }
        .navigationTitle("Nearby places")
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
    }

    private func centerMap() {
        if let center = nearby.coordinate {
            position = .region(MKCoordinateRegion(center: center,
                                                   latitudinalMeters: 1_500, longitudinalMeters: 1_500))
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
        .perkList()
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


struct PurchaseWizard: View {
    let complete: (SpendCategory?, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var category: SpendCategory?
    @State private var amount: String

    init(initialCategory: SpendCategory?, amount: String, complete: @escaping (SpendCategory?, String) -> Void) {
        self.complete = complete
        _category = State(initialValue: initialCategory)
        _amount = State(initialValue: amount)
    }

    var body: some View {
        Form {
            Section {
                Picker("Category", selection: $category) {
                    Text("Use my location").tag(Optional<SpendCategory>.none)
                    ForEach(SpendCategory.allCases) { Text($0.title).tag(Optional($0)) }
                }
                TextField("Purchase amount ($), optional", text: $amount)
                #if os(iOS)
                    .keyboardType(.decimalPad)
                #endif
            } footer: {
                Text("Adding an amount lets Perkfolio check activated offers with minimum spends.")
            }
            Button("Compare my cards", systemImage: "arrow.right") {
                complete(category, amount)
                dismiss()
            }
            .disabled(!amount.isEmpty && decimalInput(amount).map { (0.01...1_000_000).contains($0) } != true)
        }
        .perkList()
        .navigationTitle("Find your best card")
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
    }
}
