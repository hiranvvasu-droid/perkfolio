import SwiftUI

struct CardPlanView: View {
    let card: CardProduct
    let save: (CardPlan) -> Void
    @State private var plan: CardPlan
    @State private var target: String
    @State private var spent: String
    @State private var saving = false
    @State private var message: String?
    @Environment(\.dismiss) private var dismiss

    init(card: CardProduct, plan: CardPlan, save: @escaping (CardPlan) -> Void) {
        self.card = card
        self.save = save
        _plan = State(initialValue: plan)
        _target = State(initialValue: plan.welcomeTarget?.formatted(.number) ?? "")
        _spent = State(initialValue: plan.amountSpent == 0 ? "" : plan.amountSpent.formatted(.number))
    }

    private var progress: Double? {
        guard let goal = decimalInput(target), goal > 0 else { return nil }
        return min(max((decimalInput(spent) ?? 0) / goal, 0), 1)
    }

    var body: some View {
        Form {
            if let message {
                Section { Text(message).font(.footnote).foregroundStyle(.secondary) }
            }
            Section("Next annual renewal") {
                Toggle("Track a renewal date", isOn: presence($plan.renewal))
                if plan.renewal != nil {
                    DatePicker("Renews", selection: date($plan.renewal), displayedComponents: .date)
                    Toggle("Remind me a week before", isOn: $plan.renewalReminder)
                }
            }
            Section {
                TextField("Reward, e.g. 60,000 points", text: $plan.welcomeReward)
                TextField("Spend target ($)", text: $target)
                #if os(iOS)
                    .keyboardType(.decimalPad)
                #endif
                TextField("Qualifying spend so far ($)", text: $spent)
                #if os(iOS)
                    .keyboardType(.decimalPad)
                #endif
                Toggle("Set a deadline", isOn: presence($plan.welcomeBy))
                if plan.welcomeBy != nil {
                    DatePicker("Deadline", selection: date($plan.welcomeBy), displayedComponents: .date)
                }
                if let progress {
                    ProgressView(value: progress) {
                        Text(progress == 1 ? "Spend target reached" : progress.formatted(.percent) + " complete")
                    }
                }
            } header: { Text("Welcome bonus") } footer: {
                Text("Use the terms and qualifying spend shown on your account.")
            }
        }
        .perkList()
        .navigationTitle(card.shortName)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(saving) }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: commit).disabled(saving || ![target, spent].allSatisfy {
                    $0.isEmpty || decimalInput($0).map { (0...1_000_000).contains($0) } == true
                })
            }
        }
        .interactiveDismissDisabled(saving)
    }

    private func presence(_ binding: Binding<Date?>) -> Binding<Bool> {
        Binding(get: { binding.wrappedValue != nil }, set: { binding.wrappedValue = $0 ? .now : nil })
    }

    private func date(_ binding: Binding<Date?>) -> Binding<Date> {
        Binding(get: { binding.wrappedValue ?? .now }, set: { binding.wrappedValue = $0 })
    }

    private func commit() {
        var updated = plan
        updated.welcomeTarget = decimalInput(target).flatMap { $0 > 0 ? $0 : nil }
        updated.amountSpent = decimalInput(spent) ?? 0
        let id = "renewal-\(card.id)"
        guard let date = updated.renewal, updated.renewalReminder else {
            updated.renewalReminder = false
            PerkNotifications.cancel(id)
            save(updated)
            dismiss()
            return
        }
        saving = true
        Task {
            defer { saving = false }
            do {
                try await PerkNotifications.deadline(date, daysBefore: 7, id: id,
                                                     title: "\(card.shortName) renews in one week",
                                                     body: "Review the annual fee and benefits in Perkfolio.")
                save(updated)
                dismiss()
            } catch {
                message = error.localizedDescription + " Turn off the reminder to save the renewal date."
            }
        }
    }
}
