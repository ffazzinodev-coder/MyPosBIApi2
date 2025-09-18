import SwiftUI
import Charts

struct MemoryExplorerView: View {
    let configurationId: String
    let userId: UUID
    @State private var selectedDate: Date = Date()
    @State private var cacheInfo: (totalEntries: Int, totalLocations: Int, memoryUsage: String) = (0, 0, "0 KB")
    @State private var memoryData: MemoryData? = nil
    @State private var isLoading: Bool = false
    @State private var error: String? = nil
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // Header con info cache
                    VStack(spacing: 12) {
                        HStack {
                            Image(systemName: "memorychip.fill")
                                .foregroundColor(.blue)
                                .font(.title2)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Memory Explorer")
                                    .font(.headline)
                                Text("Dati in memoria del device")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                        }
                        
                        // Cache info card
                        HStack(spacing: 16) {
                            InfoCard(title: "Cache Entries", value: "\(cacheInfo.totalEntries)", icon: "folder.fill", color: .blue)
                            InfoCard(title: "Locations", value: "\(cacheInfo.totalLocations)", icon: "mappin.and.ellipse", color: .green)
                            InfoCard(title: "Memory", value: cacheInfo.memoryUsage, icon: "internaldrive.fill", color: .orange)
                        }
                    }
                    .padding()
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.08)))
                    
                    // Date picker
                    DatePicker("Seleziona data", selection: $selectedDate, displayedComponents: .date)
                        .datePickerStyle(.compact)
                        .padding(.horizontal)
                    
                    // Data content
                    if let data = memoryData {
                        VStack(spacing: 16) {
                            // KPI Summary
                            KPISummaryCard(
                                revenue: data.totalRevenue,
                                orders: data.totalOrders,
                                locations: data.locations.count,
                                activeLocations: data.locations.filter { $0.orders > 0 }.count
                            )
                            
                            // Locations list
                            LocationsListCard(locations: data.locations)
                            
                            // Weekly trend (if available)
                            if !data.weeklySeries.isEmpty {
                                WeeklyTrendCard(points: data.weeklySeries)
                            }
                        }
                    } else if isLoading {
                        VStack(spacing: 12) {
                            ProgressView()
                            Text("Caricamento dati in memoria...")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 200)
                    } else if let error = error {
                        VStack(spacing: 12) {
                            Image(systemName: "exclamationmark.triangle")
                                .font(.title2)
                                .foregroundColor(.orange)
                            Text("Errore")
                                .font(.headline)
                            Text(error)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity, minHeight: 200)
                    } else {
                        VStack(spacing: 12) {
                            Image(systemName: "tray")
                                .font(.title2)
                                .foregroundColor(.secondary)
                            Text("Nessun dato in memoria")
                                .font(.headline)
                            Text("I dati verranno caricati dopo un refresh")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity, minHeight: 200)
                    }
                }
                .padding()
            }
            .navigationTitle("Memory Explorer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Chiudi") {
                        dismiss()
                    }
                }
            }
            .onAppear {
                loadCacheInfo()
                loadMemoryData()
            }
            .onChange(of: selectedDate) { _, _ in
                loadMemoryData()
            }
        }
    }
    
    private func loadCacheInfo() {
        cacheInfo = DeviceMemoryManager.shared.getCacheInfo()
    }
    
    private func loadMemoryData() {
        guard let configUUID = UUID(uuidString: configurationId) else {
            error = "Configuration ID non valido"
            return
        }
        
        isLoading = true
        error = nil
        
        Task {
            do {
                // Ottieni org_identifier dalla configurazione
                let orgIdentifier = try await getOrgIdentifier(for: configUUID)
                
                // Carica dati dalla memoria
                let (revenue, orders, locations) = DeviceMemoryManager.shared.fetchSalesData(
                    org: orgIdentifier,
                    date: selectedDate,
                    configId: configUUID
                )
                
                // Carica serie settimanali se disponibili
                let dates = lastSevenDates(endingAt: selectedDate)
                let weeklySeries = DeviceMemoryManager.shared.fetchWeeklySeries(
                    org: orgIdentifier,
                    dates: dates,
                    configId: configUUID
                )
                
                await MainActor.run {
                    memoryData = MemoryData(
                        totalRevenue: revenue,
                        totalOrders: orders,
                        locations: locations.map { LocationData(
                            locRef: $0.locRef,
                            name: $0.name,
                            revenue: $0.revenue,
                            orders: $0.orders
                        )},
                        weeklySeries: weeklySeries.all
                    )
                    isLoading = false
                }
            } catch {
                await MainActor.run {
                    self.error = error.localizedDescription
                    isLoading = false
                }
            }
        }
    }
    
    private func getOrgIdentifier(for configId: UUID) async throws -> String {
        #if canImport(Supabase)
        struct ConfigRow: Decodable {
            let org_identifier: String
        }
        
        let rows: [ConfigRow] = try await SupabaseManager.shared.client
            .from("biapi_configurations")
            .select("org_identifier")
            .eq("id", value: configId.uuidString)
            .limit(1)
            .execute()
            .value
        
        guard let config = rows.first else {
            throw NSError(domain: "MemoryExplorer", code: 0, userInfo: [NSLocalizedDescriptionKey: "Configuration not found"])
        }
        
        return config.org_identifier
        #else
        throw NSError(domain: "MemoryExplorer", code: 0, userInfo: [NSLocalizedDescriptionKey: "Supabase non disponibile"])
        #endif
    }
    
    private func lastSevenDates(endingAt end: Date) -> [Date] {
        var dates: [Date] = []
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let endDay = cal.startOfDay(for: end)
        for i in stride(from: 6, through: 0, by: -1) {
            if let d = cal.date(byAdding: .day, value: -i, to: endDay) { dates.append(d) }
        }
        return dates
    }
}

// MARK: - Data Models
struct MemoryData {
    let totalRevenue: Double
    let totalOrders: Int
    let locations: [LocationData]
    let weeklySeries: [DailyPoint]
}

struct LocationData {
    let locRef: String
    let name: String
    let revenue: Double
    let orders: Int
}

// MARK: - UI Components
private struct InfoCard: View {
    let title: String
    let value: String
    let icon: String
    let color: Color
    
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundColor(color)
            Text(value)
                .font(.headline.weight(.semibold))
                .monospacedDigit()
            Text(title)
                .font(.caption2)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.05)))
    }
}

private struct KPISummaryCard: View {
    let revenue: Double
    let orders: Int
    let locations: Int
    let activeLocations: Int
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Riepilogo Giornaliero")
                .font(.headline)
            
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                KPICard(title: "Revenue", value: revenue.formatted(.currency(code: "EUR")), icon: "eurosign.circle.fill", color: .green)
                KPICard(title: "Ordini", value: orders.formatted(.number), icon: "cart.fill", color: .blue)
                KPICard(title: "Location Totali", value: locations.formatted(.number), icon: "mappin.and.ellipse", color: .purple)
                KPICard(title: "Location Attive", value: activeLocations.formatted(.number), icon: "checkmark.circle.fill", color: .orange)
            }
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.08)))
    }
}

private struct KPICard: View {
    let title: String
    let value: String
    let icon: String
    let color: Color
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: icon)
                    .foregroundColor(color)
                Spacer()
            }
            Text(value)
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(title)
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(.thinMaterial))
    }
}

private struct LocationsListCard: View {
    let locations: [LocationData]
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Location in Memoria")
                .font(.headline)
            
            if locations.isEmpty {
                Text("Nessuna location in memoria")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 100)
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(Array(locations.enumerated()), id: \.offset) { index, location in
                        LocationRow(location: location)
                        if index < locations.count - 1 {
                            Divider()
                        }
                    }
                }
            }
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.08)))
    }
}

private struct LocationRow: View {
    let location: LocationData
    
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "mappin.and.ellipse")
                .foregroundColor(.indigo)
                .frame(width: 20)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(location.name)
                    .font(.body.weight(.semibold))
                Text(location.locRef)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .textCase(.uppercase)
                    .monospaced()
            }
            
            Spacer()
            
            VStack(alignment: .trailing, spacing: 2) {
                Text(location.revenue.formatted(.currency(code: "EUR").precision(.fractionLength(0))))
                    .font(.callout.weight(.semibold))
                    .monospacedDigit()
                Text("\(location.orders) ordini")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct WeeklyTrendCard: View {
    let points: [DailyPoint]
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Trend Settimanale")
                .font(.headline)
            
            if points.isEmpty {
                Text("Nessun dato settimanale disponibile")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 100)
            } else {
                Chart {
                    ForEach(Array(points.enumerated()), id: \.offset) { index, point in
                        LineMark(
                            x: .value("Giorno", index),
                            y: .value("Revenue", point.revenue)
                        )
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                        .foregroundStyle(Color.accentColor)
                        
                        PointMark(
                            x: .value("Giorno", index),
                            y: .value("Revenue", point.revenue)
                        )
                        .symbolSize(16)
                        .foregroundStyle(Color.accentColor.opacity(0.6))
                    }
                }
                .frame(height: 150)
                .chartXScale(domain: 0...6)
                .chartYScale(domain: 0...(points.map { $0.revenue }.max() ?? 1) * 1.1)
                .chartXAxis {
                    AxisMarks(values: Array(0...6)) { value in
                        AxisGridLine()
                        AxisTick()
                    }
                }
                .chartYAxis(.hidden)
            }
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.08)))
    }
}

#Preview {
    MemoryExplorerView(
        configurationId: "9f79dccf-a6b2-4ce3-b4b4-74c7cc309f44",
        userId: UUID()
    )
}
