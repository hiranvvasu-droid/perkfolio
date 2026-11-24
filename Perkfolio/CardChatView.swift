import Security
import SwiftUI

private struct ChatMessage: Identifiable, Encodable {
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
        rates = card.rates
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
        case .setup: "Enter the server address and pairing code in Connection."
        case .connection: "Couldn’t reach the chat server. Check the address and that the server is running."
        case .server(let message): message
        }
    }
}

enum ChatConnection {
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
    @AppStorage("perkfolio.chat.server") private var server = ""
    @State private var messages: [ChatMessage] = []
    @State private var draft = ""
    @State private var pending = false
    @State private var showConnection = false
    @State private var error: String?

    private var question: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if messages.isEmpty { welcome }
                    ForEach(messages) { message in
                        Text(verbatim: message.text)
                            .textSelection(.enabled)
                            .padding(13)
                            .background(message.role == .user ? Theme.accent.opacity(0.15) : .primary.opacity(0.06),
                                        in: RoundedRectangle(cornerRadius: 16))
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
                .padding(18)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: messages.count) { _, _ in
                withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .onChange(of: pending) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
        }
        .safeAreaInset(edge: .bottom) {
            HStack(alignment: .bottom, spacing: 10) {
                TextField("Ask about a purchase…", text: $draft, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...4)
                Button("Send", systemImage: "arrow.up.circle.fill", action: send)
                    .labelStyle(.iconOnly).font(.title)
                    .disabled(pending || question.isEmpty || question.count > 2_000)
            }
            .padding(.horizontal, 16).padding(.vertical, 9)
            .background(.regularMaterial)
        }
        .navigationTitle("Ask AI")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Connection", systemImage: "gearshape") { showConnection = true }
            }
            if !messages.isEmpty {
                ToolbarItem(placement: .secondaryAction) {
                    Button("New chat", systemImage: "square.and.pencil") {
                        messages = []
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
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "sparkles").font(.largeTitle).foregroundStyle(Theme.accent)
            Text("Which card should I use?").font(.system(.title, design: .serif, weight: .semibold))
            Text("Ask about a purchase. The answer uses the cards in your wallet and your point values.")
                .foregroundStyle(.secondary)
            if server.isEmpty {
                Button("Set up AI chat", systemImage: "link") { showConnection = true }
                    .buttonStyle(.borderedProminent)
            }
            Button("Which card for a hotel stay?") { draft = "Which card should I use for a hotel stay?" }
                .buttonStyle(.bordered)
            Button("Which card should I use for dinner?") { draft = "Which of my cards should I use for dinner?" }
                .buttonStyle(.bordered)
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func send() {
        guard !pending, !question.isEmpty, question.count <= 2_000 else { return }
        guard !wallet.cardIDs.isEmpty else {
            error = "Add a card to your wallet first."
            return
        }
        guard ChatConnection.endpoint(server) != nil, !PairingCode.load().isEmpty else {
            showConnection = true
            return
        }
        messages.append(ChatMessage(role: .user, text: question))
        draft = ""
        ask()
    }

    private func ask() {
        guard !pending, messages.last?.role == .user else { return }
        let payload = ChatRequest(messages: Array(messages.suffix(9)), cardIDs: wallet.cardIDs.sorted(),
                                  pointValues: wallet.pointValues.filter { wallet.cardIDs.contains($0.key) },
                                  customCards: wallet.customCards.filter { wallet.cardIDs.contains($0.id) }.map(ChatCard.init),
                                  issuerCards: wallet.issuerCards.filter { wallet.cardIDs.contains($0.id) })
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
                Text("Enter the address and pairing code from the Perkfolio server on your Mac. Your OpenAI key stays on the server.")
            }
            if saveError { Text("Couldn’t save the pairing code.").foregroundStyle(.secondary) }
        }
        .onAppear { address = server; token = PairingCode.load() }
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
