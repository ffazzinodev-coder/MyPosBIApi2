import SwiftUI

struct LocationsView: View {
    let configurationId: String
    let date: Date
    let userId: UUID
    var initialLocations: [TopLocation] = []

    @State private var locations: [TopLocation] = []
    @State private var searchText: String = ""
    @State private var isLoading: Bool = false
    @State private var error: String?

    var body: some View {
        List {
            ForEach(filtered) { loc in
                NavigationLink(value: Route.tickets(code: loc.code, name: loc.name)) {
                    HStack(alignment: .firstTextBaseline) {
                        Image(systemName: "mappin.and.ellipse").foregroundColor(.indigo)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(loc.name).font(.body.weight(.semibold))
                            Text(loc.code)
                                .font(.caption2)
                                .foregroundColor(.secondary)
                                .textCase(.uppercase)
                                .monospaced()
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 4) {
                            Text(loc.revenue.formatted(.currency(code: "EUR").precision(.fractionLength(0))))
                                .font(.callout.weight(.semibold))
                                .monospacedDigit()
                            Text("Ordini: \(loc.orders)")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            if isLoading { ProgressView().frame(maxWidth: .infinity, alignment: .center) }
            if let error { Text(error).foregroundColor(.red) }
        }
        .navigationTitle("Locations")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Cerca location o codice")
        .navigationDestination(for: Route.self) { route in
            switch route {
            case .tickets(let code, let name):
                LocationTicketsView(configurationId: configurationId, date: date, locRef: code, locationName: name)
            }
        }
        .task { await load() }
    }

    enum Route: Hashable { case tickets(code: String, name: String) }

    private var filtered: [TopLocation] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return locations }
        return locations.filter { $0.name.lowercased().contains(q) || $0.code.lowercased().contains(q) }
    }

    @MainActor
    private func load() async {
        if !initialLocations.isEmpty { locations = initialLocations }
        #if canImport(Supabase)
        isLoading = true
        defer { isLoading = false }
        do {
            let latest = try await TicketService.shared.fetchLocationsAndTotals(date: date, configurationId: configurationId, userId: userId)
            locations = latest
        } catch {
            if locations.isEmpty { self.error = error.localizedDescription }
        }
        #endif
    }
}

extension TopLocation: Identifiable {
    var id: String { code }
}
