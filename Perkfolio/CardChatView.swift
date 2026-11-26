import Security
import SwiftUI

struct ChatMessage: Identifiable, Encodable {
    enum Role: String, Encodable { case user, assistant }
    var id = UUID()
    let role: Role
    let text: String

    enum CodingKeys: String, CodingKey { case role, text }
}

private struct ChatRequest: Encodable {
    let messages: [ChatMessage]
    let cardIDs: [String]
    let pointValues: [String: Double]
    let customCards: [ChatCard]
    let issuerCards: [CardProduct]
}

private struct ChatCard: Encodable {
    let id: String
    let issuer: String
    let name: String
    let kind: RewardKind
    let rates: [String: Double]

    init(_ card: CustomCard) {
        id = card.id
        issuer = card.issuer
        name = card.name
        kind = card.kind
        rates = card.rates.filter { SpendCategory.chatServerKeys.contains($0.key) }
    }
}

private extension CardProduct {
    var chatSnapshot: CardProduct {
        var card = self
        let keys = SpendCategory.chatServerKeys
        card.rates = rates.filter { keys.contains($0.key) }
        card.rateTerms = rateTerms?.filter { keys.contains($0.key) }
        card.rateSources = rateSources?.filter { keys.contains($0.key) }
        if card.rates["hilton"] == nil, let directHotelRate = rates["hotels"] {
            card.rates["hilton"] = directHotelRate
        }
        if card.rates["gas"] == nil, let usGasRate = rates["usGas"] {
            card.rates["gas"] = usGasRate
            card.rateTerms = (card.rateTerms ?? [:]).merging(["gas": "Eligible U.S. gas stations."],
                                                            uniquingKeysWith: { current, _ in current })
        }
        card.benefits = benefits.map { benefit in
            var sourced = benefit
            sourced.source = benefit.source ?? source
            return sourced
        }
        return card
    }
}

private struct ChatReply: Decodable {
    let reply: String?
    let error: String?
}

private enum ChatError: LocalizedError {
    case setup, connection, server(String)

    var errorDescription: String? {
        switch self {
        case .setup: "Enter your pairing code in Connection."
        case .connection: "Couldn’t reach the chat server. Check the address and that the server is running."
        case .server(let message): message
        }
    }
}

enum ChatConnection {
    static let hostedServer = "https://perkfolio-chat.onrender.com"
    static let serverPreference = "perkfolio.chat.server"
    static var browserPairingCode: String {
        let address = UserDefaults.standard.string(forKey: serverPreference) ?? hostedServer
        guard endpoint(address)?.host == endpoint(hostedServer)?.host else { return "" }
        return PairingCode.load()
    }

    static func prepareHostedConnection() {
        let defaults = UserDefaults.standard
        let saved = defaults.string(forKey: serverPreference) ?? ""
        if saved.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            defaults.set(hostedServer, forKey: serverPreference)
        }

        #if DEBUG
        // A signed Xcode launch can pair this device once without bundling a secret.
        let environmentKey = "PERKFOLIO_BOOTSTRAP_PAIRING_CODE"
        guard let value = ProcessInfo.processInfo.environment[environmentKey] else { return }
        unsetenv(environmentKey)
        let code = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard code.range(of: #"^[A-Za-z0-9_+\/=-]{16,128}$"#, options: .regularExpression) != nil,
              PairingCode.save(code) else { return }
        defaults.set(hostedServer, forKey: serverPreference)
        print("Perkfolio hosted connection saved.")
        fflush(nil)
        #endif
    }

    static func endpoint(_ address: String, route: [String] = ["chat"]) -> URL? {
        guard let parts = URLComponents(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil,
              parts.query == nil, parts.fragment == nil, let url = parts.url else { return nil }
        if parts.scheme == "https" { return route.reduce(url) { $0.appendingPathComponent($1) } }
        #if DEBUG
        if parts.scheme == "http", host.lowercased().hasSuffix(".local") || host == "localhost" {
            return route.reduce(url) { $0.appendingPathComponent($1) }
        }
        #endif
        return nil
    }

    private static func request<Payload: Encodable>(address: String, route: [String], token: String,
                                                      payload: Payload, timeout: TimeInterval) async throws -> (Data, Int) {
        guard let endpoint = endpoint(address, route: route), !token.isEmpty else { throw ChatError.setup }
        var request = URLRequest(url: endpoint, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(payload)
        let data: Data
        let response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: request) }
        catch { throw ChatError.connection }
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw ChatError.connection }
        return (data, status)
    }

    fileprivate static func ask(address: String, token: String, payload: ChatRequest) async throws -> String {
        let (data, status) = try await request(address: address, route: ["chat"], token: token,
                                               payload: payload, timeout: 60)
        let body = try? JSONDecoder().decode(ChatReply.self, from: data)
        guard status == 200, let reply = body?.reply, !reply.isEmpty else {
            throw ChatError.server(body?.error ?? "The chat server couldn’t answer. Try again.")
        }
        return reply
    }

    struct CardLookupReply: Decodable {
        let status: String
        let choices: [String]
        let card: CardProduct?
    }

    static func lookup(address: String, name: String) async throws -> CardLookupReply {
        let (data, status) = try await request(address: address, route: ["cards", "lookup"], token: PairingCode.load(),
                                               payload: ["name": name], timeout: 95)
        if status == 404 {
            throw ChatError.server("Update or restart the Perkfolio server to enable issuer lookup.")
        }
        guard status == 200, let body = try? JSONDecoder().decode(CardLookupReply.self, from: data) else {
            let error = try? JSONDecoder().decode(ChatReply.self, from: data)
            throw ChatError.server(error?.error ?? "Couldn’t finish checking the issuer. Try again.")
        }
        return body
    }

    static func isConfigured(_ address: String) -> Bool {
        endpoint(address) != nil && !PairingCode.load().isEmpty
    }

}

private enum PairingCode {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.perkfolio.walletprototype.chat",
        kSecAttrAccount as String: "server-pairing"
    ]

    static func load() -> String {
        var query = query
        query[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    static func save(_ value: String) -> Bool {
        let data = Data(value.utf8)
        let update = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
}

struct CardChatView: View {
    let wallet: Wallet
    @AppStorage(ChatConnection.serverPreference) private var server = ChatConnection.hostedServer
    let cards: [CardProduct]
    let offers: [SavedOffer]
    @Binding var messages: [ChatMessage]
    @State private var shareOffers = false
    @State private var lastOfferContext = ""
    @State private var draft = ""
    @State private var pending = false
    @State private var showConnection = false
    @State private var error: String?

    private var question: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if messages.isEmpty { welcome }
                    ForEach(messages) { message in
                        Text(verbatim: message.text)
                            .textSelection(.enabled)
                            .padding(16)
                            .background(message.role == .user ? Theme.accentSurface : Theme.surface,
                                        in: .rect(cornerRadius: 19))
                            .frame(maxWidth: .infinity, alignment: message.role == .user ? .trailing : .leading)
                            .accessibilityLabel("\(message.role == .user ? "You" : "Perkfolio"): \(message.text)")
                    }
                    if pending { ProgressView("Considering your cards…") }
                    if let error {
                        Text(error).font(.footnote).foregroundStyle(.secondary)
                        Button("Retry", systemImage: "arrow.clockwise", action: ask)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(Theme.pagePadding)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: messages.count) { _, _ in
                withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .onChange(of: pending) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
        }
        .background(Theme.page)
        .safeAreaInset(edge: .bottom) {
            HStack(alignment: .bottom, spacing: 12) {
                TextField("Ask about a purchase…", text: $draft, axis: .vertical)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 12)
                    .lineLimit(1...4)
                    .background(Theme.surface, in: .rect(cornerRadius: 17))
                    .overlay { RoundedRectangle(cornerRadius: 17).strokeBorder(Theme.border).allowsHitTesting(false) }
                Button("Send", systemImage: "arrow.up.circle.fill", action: send)
                    .labelStyle(.iconOnly).font(.largeTitle)
                    .frame(minWidth: 44, minHeight: 44)
                    .disabled(pending || question.isEmpty || question.count > 2_000)
            }
            .padding(.horizontal, Theme.pagePadding)
            .padding(.vertical, 12)
            .background(Theme.page)
        }
        .navigationTitle("Ask AI")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Connection", systemImage: "gearshape") { showConnection = true }
            }
            ToolbarItem(placement: .secondaryAction) {
                Toggle("Include relevant saved offers", isOn: $shareOffers).disabled(pending)
            }
            if !messages.isEmpty {
                ToolbarItem(placement: .secondaryAction) {
                    Button("New chat", systemImage: "square.and.pencil") {
                        messages = []
                        lastOfferContext = ""
                        error = nil
                    }
                    .disabled(pending)
                }
            }
        }
        .sheet(isPresented: $showConnection) {
            NavigationStack { ChatSetupView(server: $server) }
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 21) {
            VStack(alignment: .leading, spacing: 13) {
                Image(systemName: "sparkles").font(.title2.weight(.semibold)).foregroundStyle(Theme.accent)
                    .frame(width: 54, height: 54)
                    .background(Theme.accentSurface, in: .rect(cornerRadius: 17))
                    .accessibilityHidden(true)
                Text("Which card should I use?")
                    .font(.system(.title2, design: .rounded, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Text("Ask about a purchase and get a recommendation based on your wallet.")
                    .foregroundStyle(.secondary)
            }
            .perkSurface(padding: 23)
            if !ChatConnection.isConfigured(server) {
                Button("Pair AI chat", systemImage: "link") { showConnection = true }
                    .buttonStyle(.borderedProminent)
            }
            VStack(alignment: .leading, spacing: 10) {
                suggestion("Which card for a hotel stay?", icon: "bed.double",
                           question: "Which card should I use for a hotel stay?")
                suggestion("Which card should I use for dinner?", icon: "fork.knife",
                           question: "Which of my cards should I use for dinner?")
            }
        }
    }

    private func suggestion(_ label: String, icon: String, question: String) -> some View {
        Button { draft = question } label: {
            Label(label, systemImage: icon)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.accent)
                .perkSurface(padding: 15, radius: 15)
        }
        .buttonStyle(.plain)
    }

    private func send() {
        guard !pending, !question.isEmpty, question.count <= 2_000 else { return }
        guard !cards.isEmpty else {
            error = "Add a card to your wallet first."
            return
        }
        guard ChatConnection.endpoint(server) != nil, !PairingCode.load().isEmpty else {
            showConnection = true
            return
        }
        lastOfferContext = shareOffers ? offerContext(for: question) : ""
        messages.append(ChatMessage(role: .user, text: question))
        draft = ""
        ask()
    }

    private func offerContext(for question: String) -> String {
        let names = Dictionary(uniqueKeysWithValues: cards.map { ($0.id, $0.shortName) })
        let matches = offers.filter {
            names[$0.cardID] != nil && (SearchText.containsPhrase($0.merchant, in: question) ||
                ($0.category.map { SearchText.containsPhrase($0.title, in: question) } ?? false))
        }
        let lines = matches.prefix(4).compactMap { offer -> String? in
            guard let card = names[offer.cardID] else { return nil }
            let scope = offer.merchant.isEmpty ? offer.category?.title ?? "" : String(offer.merchant.prefix(65))
            let end = offer.expiresOn.map { " Ends " + $0.formatted(date: .abbreviated, time: .omitted) + "." } ?? ""
            return "\(card), \(scope): \(offer.termsSummary).\(end)"
        }
        guard !lines.isEmpty else { return "" }
        return "\n\nMy saved, activated offers (check eligibility and restrictions):\n" + lines.joined(separator: "\n")
    }

    private func ask() {
        guard !pending, messages.last?.role == .user else { return }
        var outbound = Array(messages.suffix(9))
        if let index = outbound.indices.last, !lastOfferContext.isEmpty {
            let user = outbound[index]
            let budget = max(0, 2_000 - user.text.count)
            if lastOfferContext.count <= budget {
                outbound[index] = ChatMessage(role: .user, text: user.text + lastOfferContext)
            }
        }
        let ownedIDs = Set(cards.map(\.id))
        let pointValues = Dictionary(uniqueKeysWithValues: cards.map {
            ($0.id, wallet.pointValues[$0.id, default: $0.defaultPointValue])
        })
        let payload = ChatRequest(messages: outbound, cardIDs: ownedIDs.sorted(), pointValues: pointValues,
                                  customCards: wallet.customCards.filter { ownedIDs.contains($0.id) }.map(ChatCard.init),
                                  issuerCards: cards.filter { $0.source != nil && !$0.isCustom }.map(\.chatSnapshot))
        let address = server
        let token = PairingCode.load()
        error = nil
        pending = true
        Task {
            defer { pending = false }
            do {
                let reply = try await ChatConnection.ask(address: address, token: token, payload: payload)
                messages.append(ChatMessage(role: .assistant, text: reply))
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

struct ChatSetupView: View {
    @Binding var server: String
    @State private var address = ""
    @State private var token = ""
    @State private var saveError = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section {
                TextField("Server address", text: $address)
                #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                #endif
                    .autocorrectionDisabled()
                SecureField("Pairing code", text: $token)
                #if os(iOS)
                    .textInputAutocapitalization(.never)
                #endif
                    .autocorrectionDisabled()
            } footer: {
                Text("The hosted server address is filled in. Use the Perkfolio pairing code from Render. For a local server, enter the address and code shown on your Mac.")
            }
            if saveError { Text("Couldn’t save the pairing code.").foregroundStyle(.secondary) }
        }
        .onAppear { address = server; token = PairingCode.load() }
        .perkList()
        .navigationTitle("Chat connection")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    let code = token.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard PairingCode.save(code) else { saveError = true; return }
                    server = address.trimmingCharacters(in: .whitespacesAndNewlines)
                    dismiss()
                }
                .disabled(ChatConnection.endpoint(address) == nil || token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }
}
