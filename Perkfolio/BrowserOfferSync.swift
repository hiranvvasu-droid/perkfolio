import CryptoKit
import Foundation
import Security

struct BrowserOfferBatch: Decodable {
    let version: Int
    let issuer: Issuer
    let sourceHost: String?
    let product: Product?
    let offers: [Entry]

    struct Product: Decodable {
        let id: String
        let name: String

        func match(in cards: [CardProduct], issuer: Issuer) -> CardProduct? {
            let candidates = cards.filter { issuer.matches($0.issuer) }
            if let exact = candidates.first(where: { $0.id == id }) { return exact }
            let words = productIdentity(name)
            let matches = candidates.filter { !words.isEmpty && productIdentity($0.name) == words }
            return matches.count == 1 ? matches.first : nil
        }

        private func productIdentity(_ label: String) -> [String] {
            SearchText.name(label).split(separator: " ").map(String.init).filter {
                !["american", "express", "amex", "bank", "of", "america", "bofa", "card", "credit", "the"].contains($0)
            }
        }
    }

    struct Entry: Decodable {
        let merchant: String
        let terms: String
        let expires: String
        let activated: Bool

        var identity: String {
            let parts = [merchant, terms].map(SearchText.name).joined(separator: "|")
            return BrowserOfferSync.hash(parts)
        }

        private static let activationLabel = #"^(?:(?:activate|enroll|add(?:\s+(?:offer|deal))?(?:\s+to\s+(?:your\s+)?card)?)\s+by|(?:activation|enrollment)\s+(?:deadline|expires(?:\s+on)?))\b"#
        private static let expiryLabel = #"^(?:(?:redeem|use|purchase|shop)\s+by|valid\s+(?:through|thru|until)|(?:(?:this\s+)?(?:offer|deal)\s+)?(?:(?:expires?|ends?)(?:\s+on)?|expiration\s+date))\b"#

        private func date(after label: Range<String.Index>?, in text: String) -> Date? {
            let suffix = String(label.map { text[$0.upperBound...] } ?? text[...])
                .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ":–—-")))
            guard let match = suffix.range(
                of: #"^(?:20\d{2}-\d{2}-\d{2}|\d{1,2}/\d{1,2}/(?:20\d{2}|\d{2})|[A-Za-z]{3,9}\.?\s+\d{1,2},?\s+20\d{2})\b"#,
                options: .regularExpression
            ) else { return nil }
            let dateText = String(suffix[match]).replacingOccurrences(of: ".", with: "")
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.isLenient = false
            let numeric = dateText.split(separator: "/")
            let patterns = numeric.count == 3 ? [numeric[2].count == 2 ? "M/d/yy" : "M/d/yyyy"] :
                ["yyyy-MM-dd", "MMM d, yyyy", "MMMM d, yyyy", "MMM d yyyy", "MMMM d yyyy"]
            for pattern in patterns {
                formatter.dateFormat = pattern
                if let value = formatter.date(from: dateText), (2020...2100).contains(
                    formatter.calendar.component(.year, from: value)
                ) { return value }
            }
            return nil
        }

        func offer(for cardID: String, issuer: Issuer, trackActivation: Bool, sourceHost: String? = nil) -> SavedOffer {
            var useBy = Set<Date>()
            var activateBy = Set<Date>()
            var unparsed: [String] = []
            for line in expires.split(whereSeparator: \.isNewline).map(String.init) {
                let text = line.trimmingCharacters(in: .whitespaces)
                let options: String.CompareOptions = [.regularExpression, .caseInsensitive]
                if let label = text.range(of: Self.activationLabel, options: options),
                   let value = date(after: label, in: text) {
                    activateBy.insert(value)
                } else if let label = text.range(of: Self.expiryLabel, options: options),
                          let value = date(after: label, in: text) {
                    useBy.insert(value)
                } else if issuer == .amex, sourceHost == nil, let value = date(after: nil, in: text) {
                    useBy.insert(value)
                } else {
                    unparsed.append(text)
                }
            }
            let origin = sourceHost ?? issuer.name
            return SavedOffer(cardID: cardID, merchant: merchant, title: merchant, details: ([terms] + unparsed).joined(separator: "\n"),
                              status: trackActivation && activated ? .activated : .available,
                              kind: .termsOnly, expiresOn: useBy.count == 1 ? useBy.first : nil,
                              activateBy: activateBy.count == 1 ? activateBy.first : nil,
                              source: "Chrome import · \(origin)", browserImportID: identity)
        }
    }

    struct ImportResult {
        var added = 0
        var activated = 0
        var datesUpdated = 0

        var summary: String {
            let updates = [
                added == 0 ? nil : "Imported \(added) new \(added == 1 ? "offer" : "offers").",
                activated == 0 ? nil : "Marked \(activated) \(activated == 1 ? "offer" : "offers") active.",
                datesUpdated == 0 ? nil : "Updated dates on \(datesUpdated) \(datesUpdated == 1 ? "offer" : "offers")."
            ].compactMap { $0 }
            return updates.isEmpty ? "These offers are already in your wallet." : updates.joined(separator: " ")
        }
    }

    static func load(_ data: Data) throws -> Self {
        guard data.count <= 384_000 else { throw BrowserOfferSync.Failure.invalidBatch }
        let batch = try JSONDecoder().decode(Self.self, from: data)
        let supportedSource = batch.sourceHost.map(Self.isValidHost) ?? [.amex, .bankOfAmerica].contains(batch.issuer)
        guard batch.version == 1, supportedSource, batch.sourceHost == nil || batch.product == nil,
              (1...500).contains(batch.offers.count),
              batch.product.map({ $0.id.range(of: #"^[a-z0-9-]{1,48}$"#, options: .regularExpression) != nil
                  && !$0.name.isEmpty && $0.name.count <= 120 }) ?? true,
              batch.offers.allSatisfy({
                  !$0.merchant.isEmpty && $0.merchant.count <= 100 && !$0.terms.isEmpty &&
                  $0.terms.count <= 280 && $0.expires.count <= 280
              }) else { throw BrowserOfferSync.Failure.invalidBatch }
        return batch
    }

    private static func isValidHost(_ host: String) -> Bool {
        guard host.count <= 253 else { return false }
        return host.range(of: #"^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$"#,
                          options: .regularExpression) != nil
    }

    func eligibleCards(in cards: [CardProduct]) -> [CardProduct] {
        issuer == .other ? cards : cards.filter { issuer.matches($0.issuer) }
    }

    func tracksActivation(for cardID: String, in cards: [CardProduct]) -> Bool {
        guard sourceHost == nil else { return false }
        if issuer == .amex && product == nil { return true }
        return product?.match(in: cards, issuer: issuer)?.id == cardID
    }

    func merge(into existing: inout [SavedOffer], cardID: String, trackActivation: Bool) -> ImportResult {
        var indices = Dictionary(existing.enumerated().compactMap { index, offer in
            offer.cardID == cardID ? offer.browserImportID.map { ($0, index) } : nil
        }, uniquingKeysWith: { first, _ in first })
        var result = ImportResult()
        for entry in offers {
            let offer = entry.offer(for: cardID, issuer: issuer,
                                    trackActivation: trackActivation && sourceHost == nil, sourceHost: sourceHost)
            if let index = indices[entry.identity] ?? matchingBankOfAmericaOffer(offer, in: existing) {
                indices[entry.identity] = index
                if existing[index].status == .available && offer.status == .activated {
                    existing[index].status = .activated
                    result.activated += 1
                }
                let updateExpiry = existing[index].expiresOn == nil && offer.expiresOn != nil
                let updateActivation = existing[index].activateBy == nil && offer.activateBy != nil
                if updateExpiry {
                    existing[index].expiresOn = offer.expiresOn
                }
                if updateActivation {
                    existing[index].activateBy = offer.activateBy
                }
                if updateExpiry || updateActivation { result.datesUpdated += 1 }
            } else {
                indices[entry.identity] = existing.count
                existing.append(offer)
                result.added += 1
            }
        }
        return result
    }

    private func matchingBankOfAmericaOffer(_ offer: SavedOffer, in existing: [SavedOffer]) -> Int? {
        // The BofA deal grid can append a channel badge absent from the detail page.
        guard issuer == .bankOfAmerica || sourceHost == "deals.merchant-rewards.com",
              offer.expiresOn != nil || offer.activateBy != nil else { return nil }
        func headline(_ details: String) -> String {
            let firstLine = details.split(whereSeparator: \.isNewline).first ?? ""
            return SearchText.name(String(firstLine.split(separator: "·").first ?? ""))
        }
        let reward = headline(offer.details)
        guard reward.rangeOfCharacter(from: .decimalDigits) != nil else { return nil }
        let merchant = SearchText.name(offer.merchant)
        let candidates = existing.indices.filter { index in
            let saved = existing[index]
            return saved.cardID == offer.cardID && saved.browserImportID != nil &&
                (saved.source == offer.source || ["Chrome import · Bank of America", "Chrome import · deals.merchant-rewards.com"].contains(saved.source)) &&
                SearchText.name(saved.merchant) == merchant && headline(saved.details) == reward
        }
        return candidates.count == 1 ? candidates.first : nil
    }
}

enum BrowserOfferSync {
    private static let relay = URL(string: "https://perkfolio-chat.onrender.com")!

    struct Session: Codable, Equatable {
        let id: String
        let readToken: String
        let uploadToken: String
        let key: Data

        var code: String { "PF2.\(id).\(uploadToken).\(BrowserOfferSync.base64URL(key))" }
    }

    struct Packet: Decodable, Identifiable {
        let id: String
        let data: String
    }

    struct Transfer: Identifiable {
        let packet: Packet
        let batch: BrowserOfferBatch
        var id: String { packet.id }
    }

    private static let keychain: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.perkfolio.browser-sync",
        kSecAttrAccount as String: "chrome-link"
    ]

    private struct Reply: Decodable {
        let packets: [Packet]?
        let readToken: String?
        let uploadToken: String?
        let error: String?
    }

    enum Failure: LocalizedError {
        case pairing, offline, invalidBatch, server(String)
        var errorDescription: String? {
            switch self {
            case .pairing: "Set up the hosted Ask AI connection before pairing Chrome. You can also import an offer file."
            case .offline: "The sync server is unavailable. Try again or import an offer file."
            case .invalidBatch: "This file or transfer does not contain a readable Perkfolio offer batch."
            case .server(let message): message
            }
        }
    }

    static func start(pairingCode: String) async throws -> Session {
        guard !pairingCode.isEmpty else { throw Failure.pairing }
        let id = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let keys = try await post("link", token: pairingCode, body: ["id": id])
        guard let read = keys.readToken, let upload = keys.uploadToken,
              read.count == 43, upload.count == 43 else { throw Failure.offline }
        let session = Session(id: id, readToken: read, uploadToken: upload, key: try randomBytes())
        let data = try JSONEncoder().encode(session)
        let attributes = [kSecValueData as String: data]
        let status = SecItemUpdate(keychain as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var entry = keychain
            entry[kSecValueData as String] = data
            entry[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            guard SecItemAdd(entry as CFDictionary, nil) == errSecSuccess else { throw Failure.offline }
        } else if status != errSecSuccess {
            throw Failure.offline
        }
        return session
    }

    static func savedSession() -> Session? {
        var query = keychain
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(Session.self, from: data)
    }

    static func clearSession() {
        SecItemDelete(keychain as CFDictionary)
    }

    static func receive(_ session: Session) async throws -> [Transfer] {
        let reply = try await post("linked/\(session.id)/pull", token: session.readToken)
        let packets = reply.packets ?? []
        let decoded = packets.compactMap { packet -> Transfer? in
            guard let sealed = Data(base64Encoded: packet.data),
                  let box = try? AES.GCM.SealedBox(combined: sealed),
                  let batch = try? AES.GCM.open(box, using: SymmetricKey(data: session.key),
                                                authenticating: Data(session.id.utf8)),
                  let decoded = try? BrowserOfferBatch.load(batch) else { return nil }
            return Transfer(packet: packet, batch: decoded)
        }
        if !packets.isEmpty && decoded.isEmpty { throw Failure.invalidBatch }
        return decoded
    }

    static func acknowledge(_ session: Session, packet: Packet) async throws {
        _ = try await post("linked/\(session.id)/ack", token: session.readToken, body: ["id": packet.id])
    }

    static func hash(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "=", with: "")
    }

    private static func randomBytes() throws -> Data {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            throw Failure.offline
        }
        return Data(bytes)
    }

    private static func post(_ route: String, token: String, body: [String: String] = [:]) async throws -> Reply {
        let url = relay.appendingPathComponent("offer-sync").appendingPathComponent(route)
        var request = URLRequest(url: url, timeoutInterval: 45)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await URLSession.shared.data(for: request)
        let reply = try? JSONDecoder().decode(Reply.self, from: data)
        guard (response as? HTTPURLResponse)?.statusCode == 200, let reply else {
            throw Failure.server(reply?.error ?? "Browser sync couldn’t finish. Try again or import an offer file.")
        }
        return reply
    }
}
