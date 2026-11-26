import PhotosUI
import SwiftUI
import Vision

struct BankImportView: View {
    let cards: [CardProduct]
    let owned: Set<String>
    @Binding var tools: WalletTools
    let addCards: ([CardProduct]) -> Void
    let openCatalog: () -> Void
    let reviewOffer: (SavedOffer) -> Void
    var startsWithOffer = false

    @Environment(\.dismiss) private var dismiss
    @State private var mode = Mode.cards
    @State private var issuer = Issuer.other
    @State private var pasted = ""
    @State private var importedCards: Set<String> = []
    @State private var photo: PhotosPickerItem?
    @State private var processing = false
    @State private var message: String?

    private enum Mode: String, CaseIterable, Identifiable {
        case cards = "Cards", offers = "Offers"
        var id: Self { self }
    }

    private var matches: [CardProduct] {
        cards.filter { card in
            !card.isCustom && (issuer == .other || issuer.matches(card.issuer)) &&
            [card.name, card.shortName].contains { name in
                SearchText.name(name).count >= 5 && SearchText.containsPhrase(name, in: pasted)
            }
        }
    }
    private var walletCards: [CardProduct] { cards.filter { owned.contains($0.id) } }

    var body: some View {
        Form {
            Section {
                Picker("Import", selection: $mode) {
                    ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                NavigationLink {
                    issuerSelection
                } label: {
                    LabeledContent("Banks you use", value: tools.issuers.isEmpty ? "Select" : "\(tools.issuers.count)")
                }
                Picker("Issuer", selection: $issuer) {
                    ForEach(Issuer.allCases) { Text($0.name).tag($0) }
                }
                if let site = issuer.website {
                    Link(destination: site) { Label("Open \(issuer.name)", systemImage: "arrow.up.right.square") }
                }
            } footer: {
                Text("Sign in on your bank’s site, then import a screenshot or paste the card names or offer terms. Screenshots are read on your device.")
            }
            Section("Card names or offer terms") {
                PhotosPicker(selection: $photo, matching: .images) {
                    Label("Choose screenshot", systemImage: "photo")
                }
                .disabled(processing)
                if processing { ProgressView("Reading screenshot…") }
                TextField("Paste text from your issuer", text: $pasted, axis: .vertical)
                    .lineLimit(3...8)
                if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
            }
            if mode == .cards {
                Section {
                    ForEach(matches) { card in
                        if owned.contains(card.id) {
                            LabeledContent(card.name, value: "In wallet")
                        } else {
                            Toggle(card.name, isOn: Binding(
                                get: { importedCards.contains(card.id) },
                                set: { chosen in
                                    if chosen { importedCards.insert(card.id) } else { importedCards.remove(card.id) }
                                }))
                        }
                    }
                    if matches.isEmpty && !pasted.isEmpty {
                        Text("No catalog cards recognized. Search by exact card name.")
                            .foregroundStyle(.secondary)
                    }
                    if !matches.isEmpty {
                        Button("Import selected cards", systemImage: "checkmark") {
                            let selected = matches.filter { importedCards.contains($0.id) && !owned.contains($0.id) }
                            addCards(selected)
                            tools.importedAt[issuer.rawValue] = .now
                            dismiss()
                        }
                        .disabled(importedCards.isEmpty)
                    }
                    Button("Add by card name", systemImage: "plus", action: openCatalog)
                } header: { Text("Review matches") }
            } else {
                Section {
                    Button("Review offer", systemImage: "checklist") {
                        guard let card = walletCards.first(where: { issuer.matches($0.issuer) }) ?? walletCards.first else { return }
                        reviewOffer(OfferImport.draft(from: pasted, issuer: issuer, cardID: card.id))
                    }
                    .disabled(pasted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || walletCards.isEmpty)
                    if walletCards.isEmpty {
                        Button("Add a card first", action: openCatalog)
                    }
                } footer: {
                    Text("Review the amount, dates, and restrictions against your issuer before saving.")
                }
            }
            if !tools.importedAt.isEmpty {
                Section("Import history") {
                    ForEach(Issuer.allCases.filter { tools.importedAt[$0.rawValue] != nil }) { bank in
                        if let date = tools.importedAt[bank.rawValue] {
                            LabeledContent(bank.name, value: date.formatted(date: .abbreviated, time: .omitted))
                        }
                    }
                }
            }
        }
        .perkList()
        .navigationTitle("Issuer import")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
        }
        .onAppear {
            if startsWithOffer { mode = .offers }
            if tools.issuers.count == 1 { issuer = tools.issuers.first ?? .other }
        }
        .onChange(of: pasted) { _, _ in selectMatches() }
        .onChange(of: issuer) { _, _ in selectMatches() }
        .task(id: photo) {
            guard let photo else { return }
            processing = true
            defer { processing = false }
            message = nil
            do {
                guard let data = try await photo.loadTransferable(type: Data.self) else { return }
                let recognized = try await Task.detached(priority: .userInitiated) {
                    let request = VNRecognizeTextRequest()
                    request.recognitionLevel = .accurate
                    try VNImageRequestHandler(data: data).perform([request])
                    return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                        .joined(separator: "\n")
                }.value
                guard !Task.isCancelled else { return }
                if recognized.isEmpty {
                    message = "No text detected. Try a clearer screenshot or paste the text."
                } else {
                    pasted = String(recognized.prefix(12_000))
                }
            } catch {
                if !Task.isCancelled { message = "Couldn’t read that photo. Try another screenshot or paste the text." }
            }
        }
    }

    private var issuerSelection: some View {
        List(Issuer.allCases) { bank in
            Toggle(bank.name, isOn: Binding(get: { tools.issuers.contains(bank) }, set: { selected in
                if selected { tools.issuers.insert(bank) } else { tools.issuers.remove(bank) }
            }))
        }
        .perkList()
        .navigationTitle("Banks you use")
    }

    private func selectMatches() { importedCards = Set(matches.map(\.id)).subtracting(owned) }
}

enum OfferImport {
    static func draft(from text: String, issuer: Issuer, cardID: String) -> SavedOffer {
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        let title = lines.first(where: { !$0.isEmpty && $0.count <= 70 }) ?? ""
        let percent = number(in: text, pattern: #"(?i)(\d+(?:\.\d+)?)\s*%\s*(?:cash\s*)?back"#)
        let cash = number(in: text, pattern: #"(?i)(?:get|earn|receive)\s+\$[ ]*([\d,.]+)\s*(?:cash\s*)?(?:back|credit)"#)
        let min = number(in: text, pattern: #"(?i)(?:spend|min(?:imum)?(?: purchase)?(?: of)?)\s+\$[ ]*([\d,.]+)"#)
        let cap = number(in: text, pattern: #"(?i)(?:up to|max(?:imum)?(?: of)?)\s+\$[ ]*([\d,.]+)"#)
        return SavedOffer(cardID: cardID, title: title, kind: percent == nil ? .amount : .percentage,
                          value: percent ?? cash ?? 0, minimumSpend: min, maxCredit: cap,
                          source: issuer == .other ? "Issuer import" : "Issuer import · \(issuer.name)")
    }

    private static func number(in text: String, pattern: String) -> Double? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let result = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(result.range(at: 1), in: text) else { return nil }
        return Double(text[range].replacingOccurrences(of: ",", with: ""))
    }
}
