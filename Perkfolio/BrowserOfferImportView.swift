import SwiftUI
import UniformTypeIdentifiers
#if os(iOS)
import UIKit
#endif

struct BrowserOfferImportView: View {
    let cards: [CardProduct]
    let preferredCardID: String?
    let commit: (BrowserOfferBatch, String) -> (added: Int, activated: Int)
    let viewOffers: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var session: BrowserOfferSync.Session?
    @State private var waiting: OfferTransfer?
    @State private var selectedCardID = ""
    @State private var busy = false
    @State private var file = false
    @State private var notice: String?
    @State private var importComplete = false
    @State private var showConnection = false
    @AppStorage(ChatConnection.serverPreference) private var server = ChatConnection.hostedServer

    private struct OfferTransfer {
        let batch: BrowserOfferBatch
        let packet: BrowserOfferSync.Packet?
    }

    var body: some View {
        List {
            if let notice {
                Section {
                    Text(notice).foregroundStyle(.secondary)
                    if importComplete {
                        Button("View your offers", systemImage: "arrow.right") {
                            viewOffers()
                            dismiss()
                        }
                        .disabled(busy)
                    }
                }
            }
            if let waiting {
                review(waiting)
            } else {
                chromeInstructions
                transfer
                Section("Saved extension file") {
                    Button("Open a file from Chrome", systemImage: "doc", action: { file = true })
                        .disabled(busy)
                }
            }
        }
        .perkList()
        .navigationTitle("Import from Chrome")
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.disabled(busy) } }
        .sheet(isPresented: $showConnection) {
            NavigationStack { ChatSetupView(server: $server) }
        }
        .fileImporter(isPresented: $file, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get()
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let handle = try FileHandle(forReadingFrom: url)
                defer { try? handle.close() }
                let data = try handle.read(upToCount: 384_001) ?? Data()
                prepare(try BrowserOfferBatch.load(data), packet: nil)
            } catch {
                notice = "Couldn’t open this offer file. Save a new JSON file from the Perkfolio extension."
            }
        }
    }

    private var chromeInstructions: some View {
        Section("On your computer") {
            VStack(alignment: .leading, spacing: 7) {
                Label("Scan your bank’s offers", systemImage: "laptopcomputer")
                    .font(.headline)
                Text("Sign in to your bank in desktop Chrome and open its Offers or Deals page. In the Perkfolio extension, click Scan this deals page.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            .padding(.vertical, 8)
        }
    }

    private var transfer: some View {
        Section {
            if let session {
                #if os(iOS)
                Button("Copy iPhone pairing code", systemImage: "doc.on.doc") {
                    UIPasteboard.general.setItems([[UTType.plainText.identifier: session.code]],
                                                 options: [.expirationDate: Date.now.addingTimeInterval(120)])
                    notice = "Paste the code into the Perkfolio extension, then click Send to iPhone."
                }
                .disabled(busy)
                #endif
                ShareLink(item: session.code) { Label("Share pairing code to your computer", systemImage: "square.and.arrow.up") }
                Button("Receive offers", systemImage: "arrow.down.circle") { receive(session) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(busy)
            } else if ChatConnection.browserPairingCode.isEmpty {
                Button("Set up Perkfolio connection", systemImage: "link") { showConnection = true }
            } else {
                Button("Create iPhone pairing code", systemImage: "link") { pair() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(busy)
            }
            if busy { ProgressView() }
        } header: {
            Text("On this iPhone")
        } footer: {
            Text(session == nil
                 ? "Paste the pairing code into the extension to send the offers to this iPhone."
                 : "After you click Send to iPhone in Chrome, tap Receive offers here and review the batch.")
        }
    }

    @ViewBuilder private func review(_ pending: OfferTransfer) -> some View {
        let batch = pending.batch
        let eligible = batch.eligibleCards(in: cards)
        let detected = batch.product?.match(in: eligible, issuer: batch.issuer)
        let tracksActivation = batch.tracksActivation(for: selectedCardID, in: eligible)
        Section {
            if let sourceHost = batch.sourceHost {
                LabeledContent("Scanned from", value: sourceHost)
                Text("Choose the card these offers belong to. Check activation with your bank.")
            } else if let detected {
                LabeledContent("Card detected", value: detected.shortName)
            } else if let product = batch.product {
                Text("\(batch.issuer.name) showed \(product.name). Add that product to Your Cards or confirm the card to use.")
            } else if batch.issuer == .bankOfAmerica {
                Text("Bank of America showed deals without naming one card. Check eligibility in Cash Back Deals and choose the card to use.")
            } else {
                Text("Chrome couldn’t identify the selected card. Choose the American Express card for this batch.")
            }
            if !eligible.isEmpty {
                Picker("Assign to", selection: $selectedCardID) {
                    Text("Choose card").tag("")
                    ForEach(eligible) { Text($0.shortName).tag($0.id) }
                }
            } else {
                Text(batch.issuer == .other ? "Add a card to Your Cards to import this batch." :
                     "Add a card from \(batch.issuer.name) to Your Cards to import this batch.")
                    .foregroundStyle(.secondary)
            }
            let activated = batch.offers.filter(\.activated).count
            LabeledContent("Offers in this batch", value: batch.offers.count.formatted())
            if activated > 0 && tracksActivation {
                LabeledContent("Marked active by issuer", value: activated.formatted())
            }
            if batch.sourceHost == nil && batch.issuer == .bankOfAmerica && !tracksActivation {
                Text("Confirm activation for this card with Bank of America after import.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Button("Import \(batch.offers.count) offers", systemImage: "square.and.arrow.down") {
                finish(pending)
            }.disabled(busy || !eligible.contains(where: { $0.id == selectedCardID }))
            Button("Back to transfer") { waiting = nil }.disabled(busy)
        } header: { Text("Review transfer") }
        Section("Offer preview") {
            ForEach(Array(batch.offers.enumerated()), id: \.offset) { _, offer in
                VStack(alignment: .leading, spacing: 5) {
                    Text(offer.merchant).font(.headline)
                    Text(offer.terms).font(.subheadline).foregroundStyle(.secondary)
                    if !offer.expires.isEmpty {
                        Text(offer.expires).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 5)
            }
        }
    }

    private func pair() {
        busy = true
        notice = nil
        importComplete = false
        Task {
            defer { busy = false }
            do {
                session = try await BrowserOfferSync.start(pairingCode: ChatConnection.browserPairingCode)
            } catch { notice = error.localizedDescription }
        }
    }

    private func receive(_ session: BrowserOfferSync.Session) {
        busy = true
        notice = nil
        importComplete = false
        Task {
            defer { busy = false }
            do {
                if let transfer = try await BrowserOfferSync.receive(session).first {
                    prepare(transfer.batch, packet: transfer.packet)
                } else {
                    notice = "No transfers waiting. Send a batch from the extension first."
                }
            } catch {
                notice = error.localizedDescription
                if notice?.contains("expired") == true { self.session = nil }
            }
        }
    }

    private func prepare(_ batch: BrowserOfferBatch, packet: BrowserOfferSync.Packet?) {
        notice = nil
        importComplete = false
        let detected = batch.product?.match(in: cards, issuer: batch.issuer)?.id
        let eligible = batch.eligibleCards(in: cards)
        let preferred = batch.product == nil ? eligible.first { $0.id == preferredCardID }?.id : nil
        selectedCardID = detected ?? preferred ?? ""
        waiting = OfferTransfer(batch: batch, packet: packet)
    }

    private func finish(_ pending: OfferTransfer) {
        let result = commit(pending.batch, selectedCardID)
        waiting = nil
        let message: String
        if result.added > 0 && result.activated > 0 {
            message = "Imported \(result.added) new offers and marked \(result.activated) existing offers active."
        } else if result.added > 0 {
            message = result.added == 1 ? "Imported 1 offer." : "Imported \(result.added) offers."
        } else if result.activated > 0 {
            message = "Marked \(result.activated) existing offers active."
        } else {
            message = "These offers are already in your wallet."
        }
        notice = message
        importComplete = true
        if let packet = pending.packet, let session {
            busy = true
            Task {
                defer { busy = false }
                do { try await BrowserOfferSync.acknowledge(session, packet: packet) }
                catch { notice = message + " The transfer may still appear until it expires." }
            }
        }
    }
}
