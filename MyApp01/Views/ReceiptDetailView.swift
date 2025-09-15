import SwiftUI

struct ReceiptDetailView: View {
    let configurationId: String
    let date: Date
    let locRef: String
    let ticket: TicketSummary

    @State private var lines: [String] = []
    @State private var isLoading = true
    @State private var error: String?
    @State private var fontSize: CGFloat = 13

    var body: some View {
        Group {
            if isLoading {
                ProgressView("Caricamento scontrino…")
            } else if let error {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle").foregroundColor(.orange)
                    Text(error).font(.footnote).foregroundColor(.secondary)
                    Button("Riprova") { Task { await load() } }
                }
            } else if lines.isEmpty {
                Text("Nessun dettaglio scontrino").foregroundColor(.secondary)
            } else {
                // Horizontal + vertical scrolling, no wrapping, compact line height
                ScrollView([.vertical, .horizontal], showsIndicators: true) {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, s in
                            Text(s)
                                .font(.system(size: fontSize, weight: .regular, design: .monospaced))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .textSelection(.enabled)
                        }
                    }
                    .padding(.vertical, 12)
                    .padding(.horizontal, 16)
                }
            }
        }
        .navigationTitle("#\(formattedCheckNumber(ticket))")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button("A-") { fontSize = max(10, fontSize - 1) }
                Button("A+") { fontSize = min(18, fontSize + 1) }
            }
        }
        .task { await load() }
    }

    @MainActor
    private func load() async {
        isLoading = true
        error = nil
        do {
            let resp = try await TicketService.shared.fetchReceiptJournal(configurationId: configurationId, locRef: locRef, date: date, guestCheckId: ticket.guestCheckId)
            lines = resp.journalTexts
        } catch {
            self.error = error.localizedDescription
        }
        isLoading = false
    }

    private func formattedCheckNumber(_ t: TicketSummary) -> String {
        if let chk = t.chkNum { return String(chk) }
        let s = String(t.guestCheckId)
        let rev = String(s.reversed())
        var parts: [String] = []
        for i in stride(from: 0, to: rev.count, by: 3) {
            let start = rev.index(rev.startIndex, offsetBy: i)
            let end = rev.index(start, offsetBy: min(3, rev.distance(from: start, to: rev.endIndex)), limitedBy: rev.endIndex) ?? rev.endIndex
            parts.append(String(rev[start..<end]))
        }
        return parts.map { String($0.reversed()) }.reversed().joined(separator: ".")
    }
}
