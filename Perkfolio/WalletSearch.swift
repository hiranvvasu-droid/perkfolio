import CoreLocation
import MapKit
import SwiftUI

struct WalletSearch: View {
    let catalog: CardCatalog
    let wallet: Wallet
    let offers: [SavedOffer]
    let coordinate: CLLocationCoordinate2D?
    let detail: (CardProduct) -> CardDetails
    let route: (WalletRoute) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var merchants: [NearbyPlace] = []
    @State private var error: String?
    @State private var searching = false

    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        List {
            if term.isEmpty {
                Button("Find a new card", systemImage: "plus") { route(.addCards) }
            } else {
                if !cards.isEmpty {
                    Section("Cards") {
                        ForEach(cards.prefix(20)) { card in
                            NavigationLink { detail(card) } label: {
                                LabeledContent(card.name, value: wallet.cardIDs.contains(card.id) ? "In wallet" : card.issuer)
                            }
                        }
                    }
                }
                if !savedOffers.isEmpty {
                    Section("Offers") {
                        ForEach(savedOffers.prefix(20)) { offer in
                            Button { route(.offer(offer)) } label: { OfferRow(offer: offer) }
                        }
                    }
                }
                if !categories.isEmpty {
                    Section("Categories") {
                        ForEach(categories) { category in
                            Button { dismiss(); route(.category(category)) } label: { Label(category.title, systemImage: category.icon) }
                        }
                    }
                }
                if term.count >= 3 {
                    Section("Apple Maps places") {
                        if searching { ProgressView("Finding places…") }
                        if let error { Text(error).foregroundStyle(.secondary) }
                        ForEach(merchants) { place in
                            Button { dismiss(); route(.place(place)) } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Label(place.name, systemImage: place.category?.icon ?? "mappin")
                                    if !place.address.isEmpty { Text(place.address).font(.caption).foregroundStyle(.secondary) }
                                }
                            }
                        }
                    }
                }
            }
        }
        .perkList()
        .navigationTitle("Search")
        .searchable(text: $query, prompt: "Cards, offers, categories, places")
        .task(id: term) { await searchPlaces(term) }
    }

    private var cards: [CardProduct] {
        catalog.cards.filter { SearchText.containsTerms(term, in: "\($0.name) \($0.issuer) \($0.shortName) \($0.program)") }
    }

    private var savedOffers: [SavedOffer] {
        offers.filter { $0.isCurrent && SearchText.containsTerms(term, in: "\($0.title) \($0.merchant) \($0.termsSummary)") }
    }

    private var categories: [SpendCategory] {
        SpendCategory.allCases.filter { SearchText.containsTerms(term, in: $0.title) }
    }

    private func searchPlaces(_ term: String) async {
        merchants = []
        error = nil
        searching = term.count >= 3
        guard searching else { return }
        do {
            try await Task.sleep(for: .milliseconds(550))
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = term
            request.resultTypes = [.pointOfInterest]
            if let coordinate {
                request.region = MKCoordinateRegion(center: coordinate, latitudinalMeters: 20_000, longitudinalMeters: 20_000)
            }
            let search = MKLocalSearch(request: request)
            let result = try await withTaskCancellationHandler {
                try await search.start()
            } onCancel: { search.cancel() }
            guard !Task.isCancelled else { return }
            var ids = Set<String>()
            merchants = result.mapItems.map { NearbyPlace(item: $0, meters: 0) }.filter { ids.insert($0.id).inserted }
            if merchants.isEmpty { error = "No places found. Try adding a city." }
        } catch {
            guard !Task.isCancelled else { return }
            self.error = "No places available for this search. Try a name and city."
        }
        searching = false
    }
}
