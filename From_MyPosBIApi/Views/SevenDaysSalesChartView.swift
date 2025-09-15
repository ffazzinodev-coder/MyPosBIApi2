import SwiftUI
import Charts

struct SevenDaysSalesChartView: View {
    let salesData: [DailySalesData]
    let isLoading: Bool
    
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSystem.Spacing.md) {
            // Header
            HStack {
                Text("Vendite Ultimi 7 Giorni")
                    .font(DesignSystem.Typography.headlineMedium)
                    .foregroundColor(.primary)
                
                Spacer()
                
                if isLoading {
                    ProgressView()
                        .scaleEffect(0.8)
                        .progressViewStyle(CircularProgressViewStyle(tint: .secondary))
                }
            }
            
            // Chart Container
            Group {
                if salesData.isEmpty || salesData.allSatisfy({ $0.totalSales == 0 }) {
                    // Empty state
                    VStack(spacing: DesignSystem.Spacing.sm) {
                        Image(systemName: "chart.line.uptrend.xyaxis")
                            .font(.system(size: 24))
                            .foregroundColor(.secondary)
                        
                        Text("Nessun dato disponibile")
                            .font(DesignSystem.Typography.bodyMedium)
                            .foregroundColor(.secondary)
                        
                        Text("I dati appariranno dopo il refresh della data corrente")
                            .font(DesignSystem.Typography.labelMedium)
                            .foregroundColor(.secondary.opacity(0.7))
                            .multilineTextAlignment(.center)
                    }
                    .frame(height: 180)
                    .frame(maxWidth: .infinity)
                } else {
                    // Chart with data
                    Chart {
                        ForEach(salesData) { data in
                            LineMark(
                                x: .value("Date", data.date, unit: .day),
                                y: .value("Sales", data.totalSales)
                            )
                            .foregroundStyle(.blue)
                            .lineStyle(.init(lineWidth: 2))
                            
                            AreaMark(
                                x: .value("Date", data.date, unit: .day),
                                y: .value("Sales", data.totalSales)
                            )
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [.blue.opacity(0.3), .blue.opacity(0.1)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            
                            PointMark(
                                x: .value("Date", data.date, unit: .day),
                                y: .value("Sales", data.totalSales)
                            )
                            .foregroundStyle(.blue)
                            .symbolSize(6)
                        }
                    }
                    .chartXAxis {
                        AxisMarks(values: .stride(by: .day)) { value in
                            if let date = value.as(Date.self) {
                                AxisValueLabel {
                                    Text(formatShortDate(date))
                                        .font(.system(size: 10))
                                        .foregroundColor(.secondary)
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
                }
            }
        }
        .compactCardStyle()
    }
    
    // MARK: - Helper Methods
    
    private func formatShortDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "dd/MM"
        formatter.locale = Locale(identifier: "it_IT")
        return formatter.string(from: date)
    }
    
    private func formatCurrency(_ value: Double) -> String {
        if value >= 1000 {
            return String(format: "%.0fK€", value / 1000)
        } else {
            return String(format: "%.0f€", value)
        }
    }
}
