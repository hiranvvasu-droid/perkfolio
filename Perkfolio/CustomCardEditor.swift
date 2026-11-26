import SwiftUI

struct CustomCardEditor: View {
    let existing: CustomCard?
    let save: (CustomCard) -> Void

    @State private var draft: CustomCard
    @State private var fee: String
    @State private var rates: [String: String]
    @Environment(\.dismiss) private var dismiss

    init(existing: CustomCard? = nil, suggestedName: String = "", save: @escaping (CustomCard) -> Void) {
        self.existing = existing
        self.save = save
        var card = existing ?? CustomCard()
        if existing == nil { card.name = String(suggestedName.prefix(80)) }
        _draft = State(initialValue: card)
        _fee = State(initialValue: card.annualFee.map { String($0) } ?? "")
        _rates = State(initialValue: card.rates.mapValues { $0.formatted(.number.grouping(.never)) })
    }

    private var cleanFee: String { trim(fee) }

    private var isValid: Bool {
        let name = trim(draft.name)
        let issuer = trim(draft.issuer)
        return (1...80).contains(name.count) && (1...80).contains(issuer.count)
            && draft.notes.count <= 1_000
            && (cleanFee.isEmpty || Int(cleanFee).map { (0...100_000).contains($0) } == true)
            && rates.values.allSatisfy { raw in
                trim(raw).isEmpty || decimal(raw).map { (0...100).contains($0) } == true
            }
    }

    var body: some View {
        Form {
            Section("Card details") {
                TextField("Issuer", text: $draft.issuer, prompt: Text("e.g. Chase"))
                TextField("Card name", text: $draft.name, prompt: Text("e.g. Freedom Flex"))
                TextField("Annual fee ($), optional", text: $fee)
                #if os(iOS)
                    .keyboardType(.numberPad)
                #endif
            }

            Section {
                Picker("Earns", selection: $draft.kind) {
                    ForEach(RewardKind.allCases) { kind in Text(kind.title).tag(kind) }
                }
                ForEach(SpendCategory.allCases) { category in
                    LabeledContent(category.title) {
                        TextField(draft.kind == .cashBack ? "%" : "×", text: rateBinding(category))
                            .multilineTextAlignment(.trailing)
                            #if os(iOS)
                            .keyboardType(.decimalPad)
                            #endif
                            .frame(minWidth: 46)
                            .accessibilityLabel(category.title)
                    }
                }
            } header: {
                Text("Rewards · optional")
            } footer: {
                Text(draft.kind == .cashBack
                     ? "Enter 2 for 2% cash back. The everyday rate applies when a category rate is left blank."
                     : "Enter 2 for 2 points or miles per dollar. The everyday rate applies when a category rate is left blank.")
            }

            Section("Benefit notes · optional") {
                TextField("e.g. Free checked bag or hotel credit", text: $draft.notes, axis: .vertical)
                    .lineLimit(3...6)
            }
        }
        .perkList()
        .navigationTitle(existing == nil ? "Add custom card" : "Edit custom card")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    guard isValid else { return }
                    draft.issuer = trim(draft.issuer)
                    draft.name = trim(draft.name)
                    draft.annualFee = Int(cleanFee)
                    draft.rates = rates.compactMapValues(decimal)
                    draft.notes = trim(draft.notes)
                    save(draft)
                    dismiss()
                }.disabled(!isValid)
            }
        }
    }

    private func rateBinding(_ category: SpendCategory) -> Binding<String> {
        Binding(get: { rates[category.rawValue, default: ""] },
                set: { rates[category.rawValue] = $0 })
    }

    private func trim(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func decimal(_ raw: String) -> Double? {
        let value = trim(raw)
        guard !value.isEmpty,
              let number = try? Double(value, format: .number, lenient: false), number.isFinite else { return nil }
        return number
    }
}
