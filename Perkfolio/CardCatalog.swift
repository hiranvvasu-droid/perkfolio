import Foundation

enum SpendCategory: String, CaseIterable, Identifiable {
    case dining, diningAbroad, gas, directFlight, southwest, hilton, everyday

    var id: String { rawValue }
    var title: String {
        switch self {
        case .dining: "Dining in the U.S."
        case .diningAbroad: "Dining outside the U.S."
        case .gas: "Gas stations"
        case .directFlight: "Flights booked with an airline"
        case .southwest: "Southwest flights booked directly"
        case .hilton: "Hilton stays booked directly"
        case .everyday: "Everyday purchases"
        }
    }

    var fallback: SpendCategory? {
        switch self {
        case .southwest: .directFlight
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
    let rates: [String: Double]
    var rewardKind: RewardKind? = nil
    let benefits: [Benefit]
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
        return Self(cards: cards.map { refreshed[$0.id] ?? $0 }
                    + issuerCards.filter { !bundled.contains($0.id) }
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
