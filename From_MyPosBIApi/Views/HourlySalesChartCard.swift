import SwiftUI
import Charts

struct HourlySalesChartCard: View {
    let hourlyData: [HourlySalesData]
    let isLoading: Bool
    let selectedDate: Date
    
    @State private var selectedHour: HourlySalesData?
    
    private var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.locale = Locale(identifier: "it_IT")
        return formatter.string(from: selectedDate)
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSystem.Spacing.md) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Vendite Orarie")
                        .font(DesignSystem.Typography.headlineMedium)
                        .foregroundColor(.primary)
                    
                    Text(formattedDate)
                        .font(DesignSystem.Typography.labelMedium)
                        .foregroundColor(.secondary)
                }
                
                Spacer()
                
                if isLoading {
                    ProgressView()
                        .scaleEffect(0.8)
                        .progressViewStyle(CircularProgressViewStyle(tint: .secondary))
                }
            }
            
            // Chart Container
            Group {
                if hourlyData.isEmpty || hourlyData.allSatisfy({ $0.sales == 0 }) {
                    // Empty state
                    VStack(spacing: DesignSystem.Spacing.sm) {
                        Image(systemName: "clock.badge.checkmark")
                            .font(.system(size: 24))
                            .foregroundColor(.secondary)
                        
                        Text("Nessun dato orario disponibile")
                            .font(DesignSystem.Typography.bodyMedium)
                            .foregroundColor(.secondary)
                        
                        Text("I dati appariranno dopo il refresh")
                            .font(DesignSystem.Typography.labelMedium)
                            .foregroundColor(.secondary.opacity(0.7))
                            .multilineTextAlignment(.center)
                    }
                    .frame(height: 180)
                    .frame(maxWidth: .infinity)
                } else {
                    // Chart with data
                    Chart {
                        ForEach(hourlyData) { data in
                            LineMark(
                                x: .value("Hour", data.formattedHour),
                                y: .value("Sales", data.sales)
                            )
                            .foregroundStyle(.orange)
                            .lineStyle(.init(lineWidth: 2))
                            
                            AreaMark(
                                x: .value("Hour", data.formattedHour),
                                y: .value("Sales", data.sales)
                            )
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [.orange.opacity(0.3), .orange.opacity(0.1)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            
                            PointMark(
                                x: .value("Hour", data.formattedHour),
                                y: .value("Sales", data.sales)
                            )
                            .foregroundStyle(.orange)
                            .symbolSize(6)
                        }
                        
                        // Highlight selected point
                        if let selectedHour = selectedHour {
                            RuleMark(x: .value("Hour", selectedHour.formattedHour))
                                .foregroundStyle(Color.orange.opacity(0.3))
                                .lineStyle(.init(lineWidth: 2, dash: [5]))
                            
                            PointMark(
                                x: .value("Hour", selectedHour.formattedHour),
                                y: .value("Sales", selectedHour.sales)
                            )
                            .foregroundStyle(.orange)
                            .symbolSize(12)
                        }
                    }
                    .chartXAxis {
                        AxisMarks { value in
                            if let hourString = value.as(String.self) {
                                let hourParts = hourString.components(separatedBy: ":")
                                if let hourInt = Int(hourParts.first ?? "") {
                                    // Adaptive labeling based on data density
                                    let shouldShowLabel = shouldShowHourLabel(hour: hourInt, totalHours: hourlyData.count)
                                    
                                    if shouldShowLabel {
                                        AxisValueLabel {
                                            Text(String(format: "%02d", hourInt))
                                                .font(.system(size: adaptiveFontSize(totalHours: hourlyData.count)))
                                                .foregroundColor(.secondary)
                                        }
                                    }
                                }
                                AxisGridLine()
                                AxisTick()
                            }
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
                        GeometryReader { geometry in
                            Rectangle()
                                .fill(Color.clear)
                                .contentShape(Rectangle())
                                .gesture(
                                    DragGesture(minimumDistance: 0)
                                        .onChanged { value in
                                            updateSelectedHour(at: value.location, geometry: geometry, proxy: proxy)
                                        }
                                        .onEnded { _ in
                                            // Keep selection for a moment then clear
                                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                                selectedHour = nil
                                            }
                                        }
                                )
                        }
                    }
                }
            }
            
            // Interactive tooltip or quick stats footer
            if !hourlyData.isEmpty {
                HStack {
                    if let selectedHour = selectedHour {
                        // Interactive tooltip
                        HStack(spacing: 4) {
                            Image(systemName: "clock.fill")
                                .font(.caption)
                                .foregroundColor(.orange)
                            Text("Ore \(selectedHour.formattedHour): \(selectedHour.formattedSales)")
                                .font(DesignSystem.Typography.labelMedium)
                                .foregroundColor(.primary)
                                .fontWeight(.medium)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.orange.opacity(0.1))
                        .cornerRadius(8)
                    } else {
                        // Default stats
                        HStack(spacing: 4) {
                            Image(systemName: "chart.line.uptrend.xyaxis")
                                .font(.caption)
                                .foregroundColor(.orange)
                            Text("Picco: \(peakHour?.formattedSales ?? "€0")")
                                .font(DesignSystem.Typography.labelMedium)
                                .foregroundColor(.secondary)
                        }
                    }
                    
                    Spacer()
                    
                    Text("\(hourlyData.count) ore attive")
                        .font(DesignSystem.Typography.labelMedium)
                        .foregroundColor(.secondary)
                }
            }
        }
        .compactCardStyle()
    }
    
    // MARK: - Computed Properties
    
    private var peakHour: HourlySalesData? {
        hourlyData.max { $0.sales < $1.sales }
    }
    
    // MARK: - Helper Methods
    
    /// Adaptive labeling algorithm based on data density
    private func shouldShowHourLabel(hour: Int, totalHours: Int) -> Bool {
        switch totalHours {
        case 0...8:
            // Show all hours for low density
            return true
        case 9...12:
            // Show every 2 hours for medium density
            return hour % 2 == 0
        case 13...16:
            // Show every 3 hours for high density
            return hour % 3 == 0
        default:
            // Show every 4 hours for very high density (17+ hours)
            return hour % 4 == 0
        }
    }
    
    /// Adaptive font size based on data density
    private func adaptiveFontSize(totalHours: Int) -> CGFloat {
        switch totalHours {
        case 0...12:
            return 10
        case 13...16:
            return 9
        default:
            return 8
        }
    }
    
    /// Update selected hour based on touch location
    private func updateSelectedHour(at location: CGPoint, geometry: GeometryProxy, proxy: ChartProxy) {
        guard let plotFrame = proxy.plotFrame else { return }
        
        let origin = geometry[plotFrame].origin
        let touchX = location.x - origin.x
        
        // Find the closest hour to the touch location
        if let hourString: String = proxy.value(atX: touchX) {
            selectedHour = hourlyData.first { $0.formattedHour == hourString }
        }
    }
    
    private func formatCurrency(_ value: Double) -> String {
        if value >= 1000 {
            return String(format: "%.0fK€", value / 1000)
        } else {
            return String(format: "%.0f€", value)
        }
    }
}

// MARK: - Preview

#Preview {
    HourlySalesChartCard(
        hourlyData: [
            HourlySalesData(hour: 8, sales: 120.50),
            HourlySalesData(hour: 9, sales: 250.75),
            HourlySalesData(hour: 10, sales: 380.25),
            HourlySalesData(hour: 11, sales: 420.00),
            HourlySalesData(hour: 12, sales: 650.80),
            HourlySalesData(hour: 13, sales: 550.40),
            HourlySalesData(hour: 14, sales: 340.20),
            HourlySalesData(hour: 15, sales: 280.90),
            HourlySalesData(hour: 16, sales: 195.30),
            HourlySalesData(hour: 17, sales: 320.15),
            HourlySalesData(hour: 18, sales: 480.70),
            HourlySalesData(hour: 19, sales: 620.45),
            HourlySalesData(hour: 20, sales: 580.30),
            HourlySalesData(hour: 21, sales: 450.85)
        ],
        isLoading: false,
        selectedDate: Date()
    )
    .padding()
}