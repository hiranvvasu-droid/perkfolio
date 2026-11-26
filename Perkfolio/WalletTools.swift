import Foundation

enum Issuer: String, CaseIterable, Identifiable, Codable {
    case amex, chase, bankOfAmerica, citi, usBank, wellsFargo, capitalOne, discover, other
    var id: String { rawValue }

    var name: String {
        switch self {
        case .amex: "American Express"
        case .chase: "Chase"
        case .bankOfAmerica: "Bank of America"
        case .citi: "Citi"
        case .usBank: "U.S. Bank"
        case .wellsFargo: "Wells Fargo"
        case .capitalOne: "Capital One"
        case .discover: "Discover"
        case .other: "Other issuer"
        }
    }

    var website: URL? {
        switch self {
        case .amex: URL(string: "https://www.americanexpress.com/")
        case .chase: URL(string: "https://www.chase.com/")
        case .bankOfAmerica: URL(string: "https://www.bankofamerica.com/")
        case .citi: URL(string: "https://www.citi.com/")
        case .usBank: URL(string: "https://www.usbank.com/")
        case .wellsFargo: URL(string: "https://www.wellsfargo.com/")
        case .capitalOne: URL(string: "https://www.capitalone.com/")
        case .discover: URL(string: "https://www.discover.com/")
        case .other: nil
        }
    }

    func matches(_ label: String) -> Bool {
        let text = SearchText.name(label)
        return self != .other && (text.contains(SearchText.name(name)) ||
            (self == .amex && text.contains("amex")) ||
            (self == .bankOfAmerica && text.contains("bofa")) ||
            (self == .usBank && text.contains("us bank")) ||
            (self == .citi && text.contains("citibank")))
    }
}

enum SearchText {
    static func name(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    static func containsTerms(_ query: String, in text: String) -> Bool {
        let available = name(text)
        return name(query).split(separator: " ").allSatisfy { available.contains($0) }
    }

    static func containsPhrase(_ phrase: String, in text: String) -> Bool {
        let normalized = name(phrase)
        guard !normalized.isEmpty else { return false }
        return " \(name(text)) ".contains(" \(normalized) ")
    }
}

enum OfferState: String, Codable, CaseIterable, Identifiable {
    case available, activated, redeemed
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

enum OfferValueKind: String, Codable, CaseIterable, Identifiable {
    case amount, percentage, termsOnly
    var id: String { rawValue }
    var title: String {
        switch self {
        case .amount: "Fixed credit"
        case .percentage: "Percent back"
        case .termsOnly: "Issuer terms"
        }
    }
}

struct SavedOffer: Codable, Identifiable, Equatable {
    var id = UUID()
    var cardID = ""
    var merchant = ""
    var title = ""
    var details = ""
    var status: OfferState = .available
    var kind: OfferValueKind = .amount
    var value: Double = 0
    var minimumSpend: Double?
    var maxCredit: Double?
    var category: SpendCategory?
    var expiresOn: Date?
    var savedAt = Date()
    var redeemedOn: Date?
    var actualSavings: Double?
    var source = "Entered by you"
    var remindBeforeExpiry = false
    var browserImportID: String?

    func isExpired(on now: Date = .now, calendar: Calendar = .current) -> Bool {
        expiresOn.map { calendar.startOfDay(for: $0) < calendar.startOfDay(for: now) } ?? false
    }

    func expiresWithin(_ days: Int, on now: Date = .now, calendar: Calendar = .current) -> Bool {
        guard status != .redeemed, let expiresOn,
              let remaining = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                                        to: calendar.startOfDay(for: expiresOn)).day else { return false }
        return (0...days).contains(remaining)
    }

    func matches(merchant name: String, category venueCategory: SpendCategory) -> Bool {
        if let category, category != venueCategory && category != venueCategory.fallback { return false }
        if merchant.isEmpty { return category != nil }
        return SearchText.containsPhrase(merchant, in: name)
    }

    func estimate(at spend: Double) -> Double? {
        guard kind != .termsOnly, status == .activated, !isExpired(), spend.isFinite, spend > 0,
              minimumSpend.map({ spend >= $0 }) ?? true else { return nil }
        let gross = kind == .amount ? value : spend * value / 100
        return min(spend, maxCredit ?? spend, gross)
    }

    var valueLabel: String {
        switch kind {
        case .amount: money(value) + " back"
        case .percentage: value.formatted(.number) + "% back"
        case .termsOnly: details.isEmpty ? "See issuer terms" : details
        }
    }

    var termsSummary: String {
        var parts = [valueLabel]
        if let minimumSpend { parts.append("spend " + money(minimumSpend)) }
        if let maxCredit { parts.append("up to " + money(maxCredit)) }
        return parts.joined(separator: " · ")
    }
}

struct CardPlan: Codable, Equatable {
    var renewal: Date?
    var welcomeTarget: Double?
    var amountSpent: Double = 0
    var welcomeBy: Date?
    var welcomeReward = ""
    var renewalReminder = false
}

struct ArrivalReminder: Identifiable, Codable, Equatable {
    var id = UUID()
    let placeID: String
    let name: String
    let cardID: String
}

enum DashboardSection: String, CaseIterable, Identifiable, Codable {
    case summary, quickActions, importCards, activity, savings, nearby, favorites, discover, renewals, matching, expiring
    var id: String { rawValue }
    var title: String {
        switch self {
        case .summary: "Wallet summary"
        case .quickActions: "Quick actions"
        case .importCards: "Issuer imports"
        case .activity: "Offer activity"
        case .savings: "Recorded savings"
        case .nearby: "Nearby places"
        case .favorites: "Favorite categories"
        case .discover: "Explore issuer offers"
        case .renewals: "Card renewals"
        case .matching: "Offers near you"
        case .expiring: "Ending soon"
        }
    }
}

struct WalletTools: Codable, Equatable {
    var issuers: Set<Issuer> = []
    var importedAt: [String: Date] = [:]
    var offers: [SavedOffer] = []
    var plans: [String: CardPlan] = [:]
    var favorites: Set<SpendCategory> = []
    var hiddenSections: Set<DashboardSection> = []
    var arrivalReminders: [ArrivalReminder] = []
    var autoPilot = false

    static func load(_ data: Data) -> Self {
        (try? JSONDecoder().decode(Self.self, from: data)) ?? Self()
    }

    var redeemed: [SavedOffer] { offers.filter { $0.status == .redeemed } }
    var creditedSavings: Double { redeemed.compactMap(\.actualSavings).reduce(0, +) }
    var active: [SavedOffer] { offers.filter { $0.status == .activated && !$0.isExpired() } }

    func streak(on now: Date = .now, calendar: Calendar = .current) -> Int {
        let days = Set(redeemed.compactMap(\.redeemedOn).map { calendar.startOfDay(for: $0) })
        var day = calendar.startOfDay(for: now)
        if !days.contains(day), let yesterday = calendar.date(byAdding: .day, value: -1, to: day) {
            day = yesterday
        }
        var count = 0
        while days.contains(day) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }
}

struct SpendRecommendation: Identifiable {
    let estimate: RewardEstimate
    let potentialOffer: SavedOffer?
    let extra: Double?
    let spend: Double?
    var id: String { estimate.id }

    var total: Double { (spend ?? 0) * estimate.score / 100 + (extra ?? 0) }

    static func compare(_ estimates: [RewardEstimate], offers: [SavedOffer], merchant: String,
                        category: SpendCategory, spend: Double?) -> [Self] {
        let matched = offers.filter { $0.status == .activated && !$0.isExpired()
            && $0.matches(merchant: merchant, category: category) }
        return estimates.map { estimate in
            let choices = matched.filter { $0.cardID == estimate.id }
            let bestForSpend = spend.flatMap { amount in
                choices.compactMap { offer in offer.estimate(at: amount).map { (offer, $0) } }
                    .max { $0.1 < $1.1 }
            }
            let nextThreshold = choices.min { ($0.minimumSpend ?? 0) < ($1.minimumSpend ?? 0) }
            return Self(estimate: estimate, potentialOffer: bestForSpend?.0 ?? nextThreshold,
                        extra: bestForSpend?.1, spend: spend)
        }.sorted {
            if $0.total != $1.total { return $0.total > $1.total }
            if $0.estimate.score != $1.estimate.score { return $0.estimate.score > $1.estimate.score }
            return $0.estimate.card.name < $1.estimate.card.name
        }
    }
}

func money(_ value: Double) -> String {
    value.formatted(.currency(code: "USD"))
}

func decimalInput(_ raw: String) -> Double? {
    let value = try? Double(raw.trimmingCharacters(in: .whitespacesAndNewlines), format: .number, lenient: false)
    return value.flatMap { $0.isFinite ? $0 : nil }
}
