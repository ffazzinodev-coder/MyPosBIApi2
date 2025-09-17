import SwiftUI

struct LocationTicketsView: View {
    let configurationId: String
    let date: Date
    let locRef: String
    let locationName: String

    @State private var tickets: [TicketSummary] = []
    @State private var isLoading: Bool = false
    @State private var error: String?
    @State private var searchText: String = ""
    @State private var orderTypeNames: [Int: String] = [:]
    @State private var selectedOrderTypes: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            // Order Type Filters
            if !availableOrderTypes.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        // "All" button
                        Button(action: {
                            selectedOrderTypes.removeAll()
                        }) {
                            Text("All")
                                .font(.caption)
                                .fontWeight(.medium)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(selectedOrderTypes.isEmpty ? Color.accentColor : Color(.systemGray5))
                                .foregroundColor(selectedOrderTypes.isEmpty ? .white : .primary)
                                .cornerRadius(16)
                        }
                        .buttonStyle(PlainButtonStyle())
                        
                        // Order type filter buttons
                        ForEach(availableOrderTypes, id: \.self) { orderType in
                            Button(action: {
                                if selectedOrderTypes.contains(orderType) {
                                    selectedOrderTypes.remove(orderType)
                                } else {
                                    selectedOrderTypes.insert(orderType)
                                }
                            }) {
                                Text(orderType)
                                    .font(.caption)
                                    .fontWeight(.medium)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(selectedOrderTypes.contains(orderType) ? Color.accentColor : Color(.systemGray5))
                                    .foregroundColor(selectedOrderTypes.contains(orderType) ? .white : .primary)
                                    .cornerRadius(16)
                            }
                            .buttonStyle(PlainButtonStyle())
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
                .background(Color(.systemBackground))
                .overlay(
                    Rectangle()
                        .frame(height: 0.5)
                        .foregroundColor(Color(.separator)),
                    alignment: .bottom
                )
            }
            
            List {
                ForEach(filteredSorted) { t in
                NavigationLink(destination: ReceiptDetailView(configurationId: configurationId, date: date, locRef: locRef, ticket: t)) {
                HStack(alignment: .center, spacing: 8) {
                    // Left: check number formatted
                    Text(formattedCheckNumber(t))
                        .font(.body.weight(.semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                    
                    // Middle: status + date + OT
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            if let closed = t.clsdFlag {
                                Image(systemName: closed ? "lock.fill" : "lock.open")
                                    .foregroundColor(closed ? .green : .orange)
                            }
                            let time = formattedTime(t)
                            if !time.isEmpty { Text(time).font(.caption).foregroundColor(.secondary) }
                        }
                        if let ot = t.otNum {
                            let label = orderTypeNames[ot] ?? "OT \(ot)"
                            Text(label).font(.caption2).foregroundColor(.secondary)
                        }
                    }
                    Spacer()
                    // Right: amount
                    Text(formatEuro(t.chkTtl))
                        .font(.body.weight(.semibold))
                        .monospacedDigit()
                }
                .padding(.vertical, 4)
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                }
            }
                if isLoading { ProgressView().frame(maxWidth: .infinity, alignment: .center) }
                if let error { Text(error).foregroundColor(.red) }
            }
        }
        .navigationTitle(locationName)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Cerca per ID")
        .task { await load() }
    }

    // Get available order types from current tickets
    private var availableOrderTypes: [String] {
        let orderTypes: [String] = tickets.compactMap { ticket in
            guard let otNum = ticket.otNum else { return nil }
            return orderTypeNames[otNum] ?? "OT \(otNum)"
        }
        return Array(Set(orderTypes)).sorted()
    }
    
    private var filtered: [TicketSummary] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        var filtered = tickets
        
        // Apply search filter
        if !q.isEmpty {
            filtered = filtered.filter {
                String($0.guestCheckId).contains(q) ||
                ($0.chkNum != nil && String($0.chkNum!).contains(q))
            }
        }
        
        // Apply order type filter
        if !selectedOrderTypes.isEmpty {
            filtered = filtered.filter { ticket in
                guard let otNum = ticket.otNum else { return false }
                let orderTypeName = orderTypeNames[otNum] ?? "OT \(otNum)"
                return selectedOrderTypes.contains(orderTypeName)
            }
        }
        
        return filtered
    }

    private var filteredSorted: [TicketSummary] {
        // Sort by chkNum desc if available, otherwise by amount desc
        let arr = filtered
        if arr.allSatisfy({ $0.chkNum != nil }) {
            return arr.sorted { ($0.chkNum ?? 0) > ($1.chkNum ?? 0) }
        } else {
            return arr.sorted { $0.chkTtl > $1.chkTtl }
        }
    }

    @MainActor
    private func load() async {
        #if canImport(Supabase)
        isLoading = true
        defer { isLoading = false }
        do {
            let rows = try await TicketService.shared.fetchTickets(date: date, configurationId: configurationId, locRef: locRef)
            tickets = rows
            // Load order type mapping for labels
            let map = try await TicketService.shared.fetchOrderTypeMappings(configurationId: configurationId)
            orderTypeNames = map
        } catch {
            self.error = error.localizedDescription
        }
        #endif
    }

    private func formattedClsd(_ s: String) -> String {
        let fmts = ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd HH:mm:ss", "dd/MM/yy HH:mm"]
        for f in fmts {
            let df = DateFormatter(); df.dateFormat = f
            if let d = df.date(from: s) { let out = DateFormatter(); out.dateFormat = "dd/MM/yy HH:mm"; return out.string(from: d) }
        }
        return s
    }

    private func formattedTime(_ t: TicketSummary) -> String {
        if let closed = t.clsdFlag, closed, let s = t.clsdLcl { return formattedClsd(s) }
        if let closed = t.clsdFlag, !closed, let s = t.opnLcl { return formattedClsd(s) }
        if let s = t.clsdLcl { return formattedClsd(s) }
        if let s = t.opnLcl { return formattedClsd(s) }
        return ""
    }

    private func formattedCheckNumber(_ t: TicketSummary) -> String {
        // If chkNum available, show as #<num>. Otherwise pretty-print guestCheckId with dot thousand separators
        if let chk = t.chkNum { return "#\(chk)" }
        let id = t.guestCheckId
        let s = String(id)
        // group from right every 3 digits with '.'
        let rev = String(s.reversed())
        var parts: [String] = []
        for i in stride(from: 0, to: rev.count, by: 3) {
            let start = rev.index(rev.startIndex, offsetBy: i)
            let end = rev.index(start, offsetBy: min(3, rev.distance(from: start, to: rev.endIndex)), limitedBy: rev.endIndex) ?? rev.endIndex
            parts.append(String(rev[start..<end]))
        }
        let grouped = parts.map { String($0.reversed()) }.reversed().joined(separator: ".")
        return "#\(grouped)"
    }
    private func formatEuro(_ value: Double) -> String {
        let nf = NumberFormatter()
        nf.locale = Locale(identifier: "it_IT")
        nf.numberStyle = .currency
        nf.currencyCode = "EUR"
        nf.maximumFractionDigits = 2
        nf.minimumFractionDigits = 2
        return nf.string(from: NSNumber(value: value)) ?? String(format: "€ %.2f", value)
    }
}
