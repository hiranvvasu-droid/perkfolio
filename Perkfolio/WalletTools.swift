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
    var activateBy: Date?
    var savedAt = Date()
    var redeemedOn: Date?
    var actualSavings: Double?
    var source = "Entered by you"
    var remindBeforeExpiry = false
    var browserImportID: String?

    var deadline: (date: Date, label: String)? {
        if status == .available, let activateBy, expiresOn.map({ activateBy <= $0 }) ?? true {
            return (activateBy, "Activate by")
        }
        return expiresOn.map { ($0, "Use by") }
    }

    var isCurrent: Bool { status != .redeemed && !isExpired() }

    func isExpired(on now: Date = .now, calendar: Calendar = .current) -> Bool {
        deadline.map { calendar.startOfDay(for: $0.date) < calendar.startOfDay(for: now) } ?? false
    }

    func expiresWithin(_ days: Int, on now: Date = .now, calendar: Calendar = .current) -> Bool {
        guard status != .redeemed, let deadline,
              let remaining = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                                        to: calendar.startOfDay(for: deadline.date)).day else { return false }
        return (0...days).contains(remaining)
    }

    func matches(merchant name: String, category venueCategory: SpendCategory) -> Bool {
        if let category, category != venueCategory && category != venueCategory.fallback { return false }
        if merchant.isEmpty { return category != nil }
        return SearchText.containsPhrase(merchant, in: name)
    }

    func isNearbyCandidate(on date: Date = .now) -> Bool {
        guard status != .redeemed, !isExpired(on: date), !SearchText.name(merchant).isEmpty else { return false }
        let terms = SearchText.name(details)
        return terms.range(
            of: #"\b(?:online|website|in app|app|delivery|shipping) only\b|\bonly (?:online|on (?:the|our) website|in (?:the|our) app)\b|\b(?:must (?:use|shop through) (?:the|this|our) link|redeem (?:through|via) (?:the|this|our) link)\b"#,
            options: .regularExpression
        ) == nil
    }

    func matchesNearby(merchant name: String, category venueCategory: SpendCategory?) -> Bool {
        if let category, category != venueCategory && category != venueCategory?.fallback { return false }
        // Place names may omit the merchant's leading article or apostrophes.
        func merchantName(_ text: String) -> String {
            let normalized = SearchText.name(text.replacingOccurrences(of: "['’]", with: "", options: .regularExpression))
            return normalized.hasPrefix("the ") ? String(normalized.dropFirst(4)) : normalized
        }
        let saved = merchantName(merchant)
        let found = merchantName(name)
        guard saved.count >= 3 else { return false }
        return SearchText.containsPhrase(saved, in: found)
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
    case summary, quickActions
    case chromeImports = "importCards"
    case activity, savings, nearby, favorites, discover, renewals, matching, expiring
    var id: String { rawValue }
    var title: String {
        switch self {
        case .summary: "Wallet summary"
        case .quickActions: "Quick actions"
        case .chromeImports: "Chrome imports"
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
    var lastChromeImportAt: Date?
    var offers: [SavedOffer] = []
    var plans: [String: CardPlan] = [:]
    var favorites: Set<SpendCategory> = []
    var hiddenSections: Set<DashboardSection> = []
    var arrivalReminders: [ArrivalReminder] = []
    var autoPilot = false

    static func load(_ data: Data) -> Self {
        (try? JSONDecoder().decode(Self.self, from: data)) ?? Self()
    }

    var latestChromeImport: Date? {
        lastChromeImportAt ?? offers.filter { $0.browserImportID != nil }.map(\.savedAt).max()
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

struct BankOfferGroup: Identifiable {
    let bank: String
    let offers: [SavedOffer]
    var id: String { bank }

    static func group(_ offers: [SavedOffer], cards: [CardProduct]) -> [Self] {
        let owners = Dictionary(cards.map { ($0.id, $0.issuer) }, uniquingKeysWith: { first, _ in first })
        let grouped = Dictionary(grouping: offers) { offer in
            let displayName = owners[offer.cardID]
            let bank = Issuer.allCases.first { $0.matches(displayName ?? offer.source) }
            return bank?.name ?? displayName ?? "Other banks"
        }
        return grouped.map { Self(bank: $0.key, offers: $0.value.sortedForDisplay()) }
            .sorted { $0.bank.localizedStandardCompare($1.bank) == .orderedAscending }
    }
}

extension Array where Element == SavedOffer {
    func sortedForDisplay() -> Self {
        sorted { left, right in
            (left.deadline?.date ?? .distantFuture, left.title, left.id.uuidString)
                < (right.deadline?.date ?? .distantFuture, right.title, right.id.uuidString)
        }
    }
}

struct NearbyOfferRecommendation {
    private static let radius = 100.0

    let card: CardProduct
    let offer: SavedOffer
    let venue: Venue

    struct Venue {
        let id: String
        let name: String
        let category: SpendCategory?
        let distance: Double
    }

    static func isClose(distance: Double, accuracy: Double) -> Bool {
        (0...65).contains(accuracy) && (0...radius).contains(distance)
    }

    static func choose(venues: [Venue], catalog: CardCatalog, wallet: Wallet, offers: [SavedOffer],
                       now: Date = .now) -> Self? {
        let cards = Dictionary(catalog.cards.filter { wallet.cardIDs.contains($0.id) }.map { ($0.id, $0) },
                               uniquingKeysWith: { first, _ in first })
        let usable = offers.filter { cards[$0.cardID] != nil && $0.isNearbyCandidate(on: now) }
        guard !usable.isEmpty else { return nil }

        for venue in venues.sorted(by: { ($0.distance, $0.id) < ($1.distance, $1.id) }) {
            guard (0...radius).contains(venue.distance) else { continue }
            let matched = usable.filter { $0.matchesNearby(merchant: venue.name, category: venue.category) }
            let active = matched.filter { $0.status == .activated }
            let candidates = active.isEmpty ? matched : active
            guard let first = candidates.first else { continue }

            let ranks = catalog.rank(wallet: wallet.cardIDs, category: venue.category ?? .everyday,
                                     pointValues: wallet.pointValues)
            let baseScores = Dictionary(ranks.map { ($0.card.id, $0.score) }, uniquingKeysWith: { first, _ in first })
            // Values with different thresholds or reward types depend on the purchase amount.
            let comparable = first.kind != .termsOnly && candidates.allSatisfy {
                $0.kind == first.kind && $0.minimumSpend == first.minimumSpend && $0.maxCredit == first.maxCredit
            }
            let picked = candidates.sorted { left, right in
                if comparable && left.value != right.value { return left.value > right.value }
                let leftScore = baseScores[left.cardID, default: 0]
                let rightScore = baseScores[right.cardID, default: 0]
                if leftScore != rightScore { return leftScore > rightScore }
                return (left.deadline?.date ?? .distantFuture, left.title, left.id.uuidString)
                    < (right.deadline?.date ?? .distantFuture, right.title, right.id.uuidString)
            }.first
            if let picked, let card = cards[picked.cardID] {
                return Self(card: card, offer: picked, venue: venue)
            }
        }
        return nil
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
