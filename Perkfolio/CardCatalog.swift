import Foundation

enum SpendCategory: String, CaseIterable, Identifiable, Codable {
    case dining, diningAbroad, gas, usGas, supermarkets, groceryOnline, pharmacy, retail
    case directFlight, southwest, hilton, hotels, carRental, transit
    case streaming, entertainment, phoneInternet, utilities, everyday

    var id: String { rawValue }
    var title: String {
        switch self {
        case .dining: "Dining in the U.S."
        case .diningAbroad: "Dining outside the U.S."
        case .gas: "Gas stations"
        case .usGas: "U.S. gas stations"
        case .supermarkets: "U.S. supermarkets"
        case .groceryOnline: "Online grocery"
        case .pharmacy: "Drugstores"
        case .retail: "Retail and online shopping"
        case .directFlight: "Flights booked with an airline"
        case .southwest: "Southwest flights booked directly"
        case .hilton: "Hilton stays booked directly"
        case .hotels: "Hotels booked directly"
        case .carRental: "Car rentals booked directly"
        case .transit: "Local transit"
        case .streaming: "Streaming"
        case .entertainment: "Entertainment"
        case .phoneInternet: "Phone and internet"
        case .utilities: "Utilities"
        case .everyday: "Everyday purchases"
        }
    }

    var icon: String {
        switch self {
        case .dining, .diningAbroad: "fork.knife"
        case .gas, .usGas: "fuelpump"
        case .supermarkets, .groceryOnline: "cart"
        case .pharmacy: "cross.case"
        case .retail: "bag"
        case .directFlight, .southwest: "airplane"
        case .hilton, .hotels: "bed.double"
        case .carRental: "car"
        case .transit: "tram"
        case .streaming: "play.tv"
        case .entertainment: "ticket"
        case .phoneInternet: "wifi"
        case .utilities: "bolt"
        case .everyday: "creditcard"
        }
    }

    static let chatServerKeys: Set<String> = ["dining", "diningAbroad", "gas", "directFlight", "southwest", "hilton", "everyday"]

    var fallback: SpendCategory? {
        switch self {
        case .southwest: .directFlight
        case .hilton: .hotels
        case .usGas: .gas
        default: nil
        }
    }
}

enum RewardKind: String, Codable, CaseIterable, Identifiable {
    case points, cashBack
    var id: String { rawValue }
    var title: String { self == .cashBack ? "Cash back" : "Points or miles" }
}

struct CardProduct: Codable, Identifiable, Hashable {
    var id: String
    let issuer: String
    let name: String
    var shortName: String
    let program: String
    let annualFee: Int?
    var defaultPointValue: Double
    let source: URL?
    let verified: String?
    var rates: [String: Double]
    var rewardKind: RewardKind? = nil
    var benefits: [Benefit]
    var rateSources: [String: URL]? = nil
    var rateTerms: [String: String]? = nil

    var isCustom: Bool { id.hasPrefix("custom-") }
    var isCashBack: Bool { rewardKind == .cashBack }

    func isSameProduct(as other: Self) -> Bool {
        let issuerWords = identityWords(issuer)
        let otherIssuerWords = identityWords(other.issuer)
        guard issuerWords == otherIssuerWords else { return false }
        return identityWords(name).filter { !issuerWords.contains($0) }
            == identityWords(other.name).filter { !otherIssuerWords.contains($0) }
    }

    private func identityWords(_ raw: String) -> [String] {
        raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .replacingOccurrences(of: "amex", with: "american express")
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty && !["credit", "card", "rewards", "bank", "national", "the"].contains($0) }
    }

    var annualFeeLabel: String {
        guard let annualFee else { return "Annual fee not entered" }
        if annualFee == 0 { return "No annual fee" }
        return "\(annualFee.formatted(.currency(code: "USD").precision(.fractionLength(0)))) annual fee"
    }

    func multiplier(for category: SpendCategory) -> Double? {
        rates[category.rawValue] ?? category.fallback.flatMap { rates[$0.rawValue] }
            ?? rates[SpendCategory.everyday.rawValue]
    }

    struct Benefit: Codable, Hashable, Identifiable {
        let title: String
        let detail: String
        var source: URL? = nil
        var id: String { title }
    }
}

struct CardCatalog {
    let cards: [CardProduct]

    static func load(from bundle: Bundle = .main) throws -> Self {
        guard let url = bundle.url(forResource: "CardCatalog", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try decode(Data(contentsOf: url))
    }

    static func decode(_ data: Data) throws -> Self {
        Self(cards: try JSONDecoder().decode([CardProduct].self, from: data))
    }

    func including(_ customCards: [CustomCard], issuerCards: [CardProduct] = []) -> Self {
        let refreshed = Dictionary(issuerCards.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        let bundled = Set(cards.map(\.id))
        let known = cards.map { bundled -> CardProduct in
            guard var latest = refreshed[bundled.id] else { return bundled }
            for (key, rate) in bundled.rates where !SpendCategory.chatServerKeys.contains(key) && latest.rates[key] == nil {
                latest.rates[key] = rate
                if let url = bundled.rateSources?[key] {
                    var sources = latest.rateSources ?? [:]
                    sources[key] = url
                    latest.rateSources = sources
                }
                if let terms = bundled.rateTerms?[key] {
                    var rateTerms = latest.rateTerms ?? [:]
                    rateTerms[key] = terms
                    latest.rateTerms = rateTerms
                }
            }
            return latest
        }
        return Self(cards: known + issuerCards.filter { !bundled.contains($0.id) }
                    + customCards.map(\.product))
    }

    func rank(wallet: Set<String>, category: SpendCategory, pointValues: [String: Double]) -> [RewardEstimate] {
        cards.compactMap { card -> RewardEstimate? in
            guard wallet.contains(card.id), let multiplier = card.multiplier(for: category) else { return nil }
            let value = card.isCashBack ? 1 : pointValues[card.id, default: card.defaultPointValue]
            return RewardEstimate(card: card, multiplier: multiplier, centsPerPoint: value)
        }.sorted {
            if $0.score == $1.score { return $0.card.name < $1.card.name }
            return $0.score > $1.score
        }
    }
}

struct RewardEstimate: Identifiable {
    let card: CardProduct
    let multiplier: Double
    let centsPerPoint: Double
    var id: String { card.id }
    var score: Double { (multiplier * centsPerPoint * 100).rounded() / 100 }
}

struct CustomCard: Codable, Identifiable, Equatable {
    var id = "custom-" + UUID().uuidString.lowercased()
    var issuer = ""
    var name = ""
    var annualFee: Int?
    var kind: RewardKind = .cashBack
    var rates: [String: Double] = [:]
    var notes = ""

    var product: CardProduct {
        let benefits = notes.isEmpty ? [] : [CardProduct.Benefit(title: "Your benefit notes", detail: notes)]
        return CardProduct(id: id, issuer: issuer, name: name, shortName: name, program: kind.title,
                           annualFee: annualFee, defaultPointValue: 1, source: nil, verified: nil,
                           rates: rates, rewardKind: kind, benefits: benefits)
    }
}

struct Wallet: Codable {
    var cardIDs: Set<String> = []
    var pointValues: [String: Double] = [:]
    var customCards: [CustomCard] = []
    var issuerCards: [CardProduct] = []

    private enum CodingKeys: String, CodingKey { case cardIDs, pointValues, customCards, issuerCards }

    init() {}

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        cardIDs = try values.decodeIfPresent(Set<String>.self, forKey: .cardIDs) ?? []
        pointValues = try values.decodeIfPresent([String: Double].self, forKey: .pointValues) ?? [:]
        customCards = try values.decodeIfPresent([CustomCard].self, forKey: .customCards) ?? []
        issuerCards = try values.decodeIfPresent([CardProduct].self, forKey: .issuerCards) ?? []
    }

    init(stored data: Data) {
        self = (try? JSONDecoder().decode(Self.self, from: data)) ?? Self()
    }
}
