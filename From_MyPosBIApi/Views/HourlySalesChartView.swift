import SwiftUI
import Charts

struct HourlySalesChartView: View {
    let guestChecks: [GuestCheck]
    let locationName: String
    let selectedDate: Date
    @Binding var isPresented: Bool
    let totalLocations: Int?
    
    @State private var hourlySales: [HourlySalesData] = []
    
    private var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.locale = Locale(identifier: "it_IT")
        return formatter.string(from: selectedDate)
    }
    
    var body: some View {
        NavigationView {
            ScrollView {
                                    VStack(spacing: DesignSystem.Spacing.lg) {
                        // Header Info
                        VStack(spacing: DesignSystem.Spacing.sm) {
                            Text(locationName)
                                .font(DesignSystem.Typography.displayMedium)
                                .foregroundColor(.primary)
                                .multilineTextAlignment(.center)
                            
                            Text(formattedDate)
                                .font(DesignSystem.Typography.bodyLarge)
                                .foregroundColor(.blue)
                        }
                        .standardPadding()
                        
                        // Chart Section
                        VStack(alignment: .leading, spacing: DesignSystem.Spacing.md) {
                            Text("Hourly Sales Trend")
                                .font(DesignSystem.Typography.headlineLarge)
                                .foregroundColor(.primary)
                            
                            if hourlySales.isEmpty {
                                VStack(spacing: DesignSystem.Spacing.lg) {
                                    Image(systemName: "chart.line.uptrend.xyaxis")
                                        .font(.system(size: 60))
                                        .foregroundColor(.secondary)
                                    
                                    Text("No data available")
                                        .font(DesignSystem.Typography.headlineMedium)
                                        .foregroundColor(.primary)
                                    
                                    Text("Try selecting a different location or date")
                                        .font(DesignSystem.Typography.bodyMedium)
                                        .foregroundColor(.secondary)
                                        .multilineTextAlignment(.center)
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .padding(DesignSystem.Spacing.xl)
                            } else {
                                HourlySalesChart(data: hourlySales)
                            }
                        }
                        .compactCardStyle()
                    
                    // Summary Stats
                    HourlyStatsSummary(data: hourlySales, guestChecks: guestChecks, locationName: locationName, totalLocations: totalLocations)
                }
                .standardPadding()
            }
            .navigationTitle("Hourly Trend")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Close") {
                        isPresented = false
                    }
                    .foregroundColor(.blue)
                }
            }
        }
        .onAppear {
            processHourlySales()
        }
    }
    
    private func processHourlySales() {
        // Group guest checks by hour from clsdLcl
        var hourlyData: [Int: Double] = [:]
        var validParsed = 0
        var invalidParsed = 0
        
        
        for (_, guestCheck) in guestChecks.enumerated() {
            if let hour = extractHourFromClsdLcl(guestCheck.clsdLcl ?? guestCheck.opnLcl) {
                hourlyData[hour, default: 0] += guestCheck.chkTtl
                validParsed += 1
            } else {
                invalidParsed += 1
            }
        }
        
        
        // Convert to array, filter out zero sales, and sort by hour
        hourlySales = hourlyData
            .filter { $0.value > 0 } // Only include hours with sales > 0
            .map { hour, sales in
                HourlySalesData(hour: hour, sales: sales)
            }.sorted { $0.hour < $1.hour }
        
    }
    
    private func extractHourFromClsdLcl(_ clsdLcl: String) -> Int? {
        // Parse clsdLcl format: "2025-08-21 15:12:00" or "2025-08-21T15:12:00"
        let components = clsdLcl.components(separatedBy: CharacterSet(charactersIn: " T"))
        guard components.count >= 2 else { return nil }
        
        let timeComponent = components[1]
        let timeparts = timeComponent.components(separatedBy: ":")
        guard let hourString = timeparts.first, let hour = Int(hourString) else { return nil }
        
        return hour
    }
}

// MARK: - Data Model

struct HourlySalesData: Identifiable {
    let id = UUID()
    let hour: Int
    let sales: Double
    
    var formattedHour: String {
        return String(format: "%02d:00", hour)
    }
    
    var formattedSales: String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = "EUR"
        formatter.maximumFractionDigits = 0
        return formatter.string(from: NSNumber(value: sales)) ?? "€0"
    }
}

// MARK: - Chart Component

struct HourlySalesChart: View {
    let data: [HourlySalesData]
    @State private var selectedIndex: Int? = nil

    var body: some View {
        Group {
            if data.isEmpty {
                VStack(spacing: DesignSystem.Spacing.sm) {
                    Image(systemName: "chart.line.uptrend.xyaxis")
                        .font(.system(size: 24))
                        .foregroundColor(.secondary)
                    
                    Text("No data available")
                        .font(DesignSystem.Typography.bodyMedium)
                        .foregroundColor(.secondary)
                    
                    Text("Try selecting a different location or date")
                        .font(DesignSystem.Typography.labelMedium)
                        .foregroundColor(.secondary.opacity(0.7))
                        .multilineTextAlignment(.center)
                }
                .frame(height: 180)
                .frame(maxWidth: .infinity)
            } else {
                Chart {
                    ForEach(data) { item in
                        LineMark(
                            x: .value("Hour", item.formattedHour),
                            y: .value("Sales", item.sales)
                        )
                        .foregroundStyle(.blue)
                        .lineStyle(.init(lineWidth: 2))
                        
                        AreaMark(
                            x: .value("Hour", item.formattedHour),
                            y: .value("Sales", item.sales)
                        )
                        .foregroundStyle(
                            LinearGradient(
                                colors: [.blue.opacity(0.3), .blue.opacity(0.1)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        
                        PointMark(
                            x: .value("Hour", item.formattedHour),
                            y: .value("Sales", item.sales)
                        )
                        .foregroundStyle(.blue)
                        .symbolSize(6)
                    }
                    if let idx = selectedIndex, data.indices.contains(idx) {
                        let sel = data[idx]
                        RuleMark(x: .value("Hour", sel.formattedHour))
                            .foregroundStyle(Color.blue.opacity(0.3))
                            .offset(yStart: -10)
                        PointMark(
                            x: .value("Hour", sel.formattedHour),
                            y: .value("Sales", sel.sales)
                        )
                        .foregroundStyle(.blue)
                    }
                }
                .chartXAxis {
                    AxisMarks { value in
                        if let hourString = value.as(String.self) {
                            // Only show labels for every 2 hours to reduce clutter
                            let hourParts = hourString.components(separatedBy: ":")
                            if let hourInt = Int(hourParts.first ?? ""), hourInt % 2 == 0 {
                                AxisValueLabel {
                                    Text(String(format: "%02d", hourInt))
                                        .font(.system(size: 10))
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                        AxisGridLine()
                        AxisTick()
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading) { value in
                        AxisValueLabel {
                            if let sales = value.as(Double.self) {
                                Text(formatCurrency(sales))
                                    .font(.system(size: 10))
                                    .foregroundColor(.secondary)
                            }
                        }
                        AxisGridLine()
                        AxisTick()
                    }
                }
                .frame(height: 180)
                .padding(.horizontal, DesignSystem.Spacing.xs)
                .chartOverlay { proxy in
                    GeometryReader { geo in
                        Rectangle().fill(.clear).contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { value in
                                        guard let plotFrame = proxy.plotFrame else { return }
                                        let origin = geo[plotFrame].origin
                                        let location = CGPoint(
                                            x: value.location.x - origin.x,
                                            y: value.location.y - origin.y
                                        )
                                        if let hour: String = proxy.value(atX: location.x) {
                                            if let idx = data.firstIndex(where: { $0.formattedHour == hour }) {
                                                selectedIndex = idx
                                            }
                                        }
                                    }
                                    .onEnded { _ in
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                                            selectedIndex = nil
                                        }
                                    }
                            )
                    }
                }
                .animation(DesignSystem.Animation.smooth, value: data.count)
            }
        }
    }
    
    // MARK: - Helper Methods
    
    private func formatCurrency(_ value: Double) -> String {
        return UIFormatters.currencyEUR.string(from: NSNumber(value: value)) ?? "€0"
    }
}



// MARK: - Summary Stats

struct HourlyStatsSummary: View {
    let data: [HourlySalesData]
    let guestChecks: [GuestCheck]
    let locationName: String
    let totalLocations: Int?
    
    private var peakHour: HourlySalesData? {
        data.max { $0.sales < $1.sales }
    }
    
    private var totalSales: Double {
        data.reduce(0) { $0 + $1.sales }
    }
    
    private var averageSales: Double {
        guard !data.isEmpty else { return 0 }
        return totalSales / Double(data.count)
    }
    
    private var averageCheckValue: Double {
        guard !guestChecks.isEmpty else { return 0 }
        let totalCheckValue = guestChecks.reduce(0) { $0 + $1.chkTtl }
        return totalCheckValue / Double(guestChecks.count)
    }
    
    private var uniqueLocationCount: Int {
        // Use the passed totalLocations if available, otherwise fallback to 1 for single location
        return totalLocations ?? 1
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSystem.Spacing.md) {
            Text("Statistics")
                .font(DesignSystem.Typography.headlineLarge)
                .foregroundColor(.primary)
            
            LazyVGrid(columns: [
                GridItem(.flexible()),
                GridItem(.flexible())
            ], spacing: DesignSystem.Spacing.md) {
                StatCard(
                    title: "Total Sales",
                    value: formatCurrency(totalSales),
                    color: .blue
                )
                
                StatCard(
                    title: "Total Locations",
                    value: "\(uniqueLocationCount)",
                    color: .green
                )
                
                StatCard(
                    title: "Total Tickets",
                    value: "\(guestChecks.count)",
                    color: .orange
                )
                
                StatCard(
                    title: "Peak Sales",
                    value: peakHour?.formattedSales ?? "€0",
                    color: .red
                )
                
                StatCard(
                    title: "Hourly Avg",
                    value: formatCurrency(averageSales),
                    color: .purple
                )
                
                StatCard(
                    title: "Avg. Check",
                    value: formatCurrencyWithDecimals(averageCheckValue),
                    color: .teal
                )
            }
        }
        .compactCardStyle()
    }
    
    private func formatCurrency(_ amount: Double) -> String {
        return UIFormatters.currencyEUR.string(from: NSNumber(value: amount)) ?? "€0"
    }
    
    private func formatCurrencyWithDecimals(_ amount: Double) -> String {
        return UIFormatters.currencyEUR2dp.string(from: NSNumber(value: amount)) ?? "€0.00"
    }
}

// MARK: - Preview

