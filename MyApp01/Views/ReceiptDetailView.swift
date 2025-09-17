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
    @Environment(\.colorScheme) private var colorScheme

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
                // Thermal-paper styled receipt with tear edges and subtle shadow.
                ScrollView([.vertical, .horizontal], showsIndicators: true) {
                    Text(lines.joined(separator: "\n"))
                        .font(.system(size: fontSize, weight: .regular, design: .monospaced))
                        .foregroundColor(receiptTextColor)
                        .multilineTextAlignment(.leading)
                        .textSelection(.enabled)
                        .lineLimit(nil)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(16)
                        .background(
                            ZStack {
                                // Thermal paper color (adapts to color scheme)
                                receiptBackgroundColor
                                // Tear edges top & bottom
                                VStack(spacing: 0) {
                                    ZigZag()
                                        .fill(receiptBackgroundColor)
                                        .frame(height: 10)
                                        .rotationEffect(.degrees(180))
                                    Spacer(minLength: 0)
                                    ZigZag()
                                        .fill(receiptBackgroundColor)
                                        .frame(height: 10)
                                }
                            }
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .shadow(color: receiptShadowColor, radius: 6, x: 0, y: 3)
                        .padding(16)
                }
                .background(Color(UIColor.systemGroupedBackground))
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
    
    // MARK: - Color Adaptation for Dark Mode
    private var receiptBackgroundColor: Color {
        switch colorScheme {
        case .dark:
            // In dark mode, use a dark paper color
            return Color(white: 0.15)
        case .light:
            // In light mode, use the original warm white
            return Color(white: 0.985)
        @unknown default:
            return Color(white: 0.985)
        }
    }
    
    private var receiptTextColor: Color {
        switch colorScheme {
        case .dark:
            // In dark mode, use light text
            return Color(white: 0.9)
        case .light:
            // In light mode, use dark text
            return Color(white: 0.1)
        @unknown default:
            return Color(white: 0.1)
        }
    }
    
    private var receiptShadowColor: Color {
        switch colorScheme {
        case .dark:
            // In dark mode, use a lighter shadow for visibility
            return Color.white.opacity(0.05)
        case .light:
            // In light mode, use the original dark shadow
            return Color.black.opacity(0.08)
        @unknown default:
            return Color.black.opacity(0.08)
        }
    }
}

// MARK: - Tear edge shape for receipt
struct ZigZag: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let step: CGFloat = 6
        let amp: CGFloat = 6
        var x: CGFloat = 0
        var up = true
        path.move(to: .zero)
        while x <= rect.width {
            let y = up ? 0 : amp
            path.addLine(to: CGPoint(x: x, y: y))
            x += step
            up.toggle()
        }
        path.addLine(to: CGPoint(x: rect.width, y: rect.height))
        path.addLine(to: CGPoint(x: 0, y: rect.height))
        path.closeSubpath()
        return path
    }
}
