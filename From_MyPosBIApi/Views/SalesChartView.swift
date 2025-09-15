import SwiftUI
import Foundation
import Supabase

struct SalesChartView: View {
    let salesData: DailySalesData?
    let previousDayData: DailySalesData?
    let isLoading: Bool
    let error: String?
    let selectedDate: Date
    let isFromCache: Bool
    let lastCacheUpdate: Date?
    let locationCount: Int
    let onRefresh: (() async -> Void)?
    let salesDataService: SalesDataService
    let configuration: BIAPIConfiguration?
    let userProfileService: UserProfileService
    let availableHeight: CGFloat
    
    @State private var showingSalesByLocation = false
    
    var body: some View {
        // Main Sales Card (no swipe)
        mainSalesCard
        .fullScreenCover(isPresented: $showingSalesByLocation) {
            SalesByLocationView(
                salesData: salesData,
                selectedDate: selectedDate,
                isFromCache: isFromCache,
                lastCacheUpdate: lastCacheUpdate,
                locationCount: locationCount,
                onRefresh: onRefresh,
                salesDataService: salesDataService,
                configuration: configuration,
                userProfileService: userProfileService
            )
        }
    }
    
    // MARK: - Main Sales Card
    
    private var mainSalesCard: some View {
        VStack(spacing: DesignSystem.Spacing.lg) {
            // Header with date above amount and Net under it
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: DesignSystem.Spacing.xs) {
                    // Date above the gross amount
                    Text(formattedDate)
                        .font(DesignSystem.Typography.headlineSmall)
                        .foregroundColor(.secondary)

                    // Amount and trend now on the left
                    if let salesData = salesData {
                        // Gross amount only; trend moved to the right side
                        HStack(alignment: .firstTextBaseline, spacing: DesignSystem.Spacing.sm) {
                            Text(formatCurrency(salesData.totalSales))
                                .font(DesignSystem.Typography.displaySmall)
                                .foregroundColor(.primary)
                        }
                        // Net sales (excluding tax) shown under total
                        if salesDataService.netSales > 0 {
                            Text("Net: \(formatCurrency(salesDataService.netSales))")
                                .font(DesignSystem.Typography.labelMedium)
                                .foregroundColor(.secondary)
                        }
                    }
                }

                Spacer()

                // Right side keeps Net and locations
                if salesData != nil {
                    VStack(alignment: .trailing, spacing: DesignSystem.Spacing.xs) {
                        // Invisible date line to align trend with gross amount line
                        Text(formattedDate)
                            .font(DesignSystem.Typography.headlineSmall)
                            .opacity(0)
                            .accessibilityHidden(true)
                        // Trend indicator aligned to the far right of the card
                        if let trendInfo = calculateTrend() {
                            VStack(alignment: .trailing, spacing: 2) {
                                HStack(spacing: 4) {
                                    Image(systemName: trendInfo.isPositive ? "arrow.up.right" : "arrow.down.right")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundColor(trendInfo.isPositive ? .green : .red)

                                    Text(trendInfo.percentageText)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(trendInfo.isPositive ? .green : .red)
                                }

                                Text("vs yesterday")
                                    .font(.system(size: 10))
                                    .foregroundColor(.secondary)
                            }
                        }

                        // Tappable location count
                        Button(action: {
                            showingSalesByLocation = true
                        }) {
                            HStack(spacing: DesignSystem.Spacing.xs) {
                                Text("\(locationCount) active locations")
                                    .font(DesignSystem.Typography.labelMedium)
                                    .foregroundColor(.blue)

                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10))
                                    .foregroundColor(.blue)
                            }
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                }
            }
            
            // Cache info and refresh button
            HStack {
                if isFromCache {
                    IconLabel(iconName: "archivebox.fill", text: "From cache", color: .blue)
                } else {
                    IconLabel(iconName: "wifi", text: "Live data", color: .green)
                }
                
                if let lastUpdate = lastCacheUpdate {
                    Text("• Updated \(formatLastUpdate(lastUpdate))")
                        .font(DesignSystem.Typography.bodySmall)
                        .foregroundColor(.secondary)
                }
                
                Spacer()
                
                if let onRefresh = onRefresh {
                    Button(action: {
                        guard !isLoading else { return }
                        Task {
                            await onRefresh()
                            let h = UIImpactFeedbackGenerator(style: .light)
                            h.impactOccurred()
                        }
                    }) {
                        if isLoading {
                            ProgressView()
                                .scaleEffect(0.8)
                                .progressViewStyle(CircularProgressViewStyle(tint: .blue))
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .foregroundColor(.blue)
                        }
                    }
                    .accessibilityLabel("Refresh sales data")
                    .disabled(isLoading)
                }
            }
        }
        .padding(DesignSystem.Spacing.lg)
        .background(Color(.systemBackground))
        .cornerRadius(12)
        .shadow(color: .black.opacity(0.1), radius: 8, x: 0, y: 4)
        .redacted(reason: isLoading ? .placeholder : [])
    }
    
    // MARK: - Trend Calculation
    
    private func calculateTrend() -> TrendInfo? {
        guard let currentSales = salesData?.totalSales,
              let previousSales = previousDayData?.totalSales,
              previousSales > 0 else {
            return nil
        }
        
        let difference = currentSales - previousSales
        let percentage = (difference / previousSales) * 100
        let isPositive = difference >= 0
        
        let percentageText: String
        if abs(percentage) >= 100 {
            percentageText = String(format: "%.0f%%", abs(percentage))
        } else if abs(percentage) >= 10 {
            percentageText = String(format: "%.0f%%", abs(percentage))
        } else {
            percentageText = String(format: "%.1f%%", abs(percentage))
        }
        
        return TrendInfo(
            isPositive: isPositive,
            percentage: abs(percentage),
            percentageText: percentageText,
            difference: abs(difference)
        )
    }
    
    // MARK: - Helper Methods
    
    private var formattedDate: String {
        let formatter = DateFormatter()
        
        if Calendar.current.isDateInToday(selectedDate) {
            return "Today"
        } else if Calendar.current.isDateInYesterday(selectedDate) {
            return "Yesterday"
        } else {
            formatter.dateStyle = .medium
            return formatter.string(from: selectedDate)
        }
    }
    
    private func formatCurrency(_ amount: Double) -> String {
        return UIFormatters.currencyEUR.string(from: NSNumber(value: amount)) ?? "€0"
    }
    
    private func formatLastUpdate(_ date: Date) -> String {
        let now = Date()
        let timeInterval = now.timeIntervalSince(date)
        
        if timeInterval < 60 {
            return "just now"
        } else if timeInterval < 3600 {
            let minutes = Int(timeInterval / 60)
            return "\(minutes)m ago"
        } else if timeInterval < 86400 {
            let hours = Int(timeInterval / 3600)
            return "\(hours)h ago"
        } else {
            let days = Int(timeInterval / 86400)
            return "\(days)d ago"
        }
    }
}

// MARK: - Section Header (Currently unused - commented for testing)

/*
struct SectionHeader: View {
    let title: String
    let subtitle: String
    let amount: Double?
    let locationCount: Int
    let isFromCache: Bool
    let lastCacheUpdate: Date?
    let onRefresh: (() async -> Void)?
    let isLoading: Bool
    
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSystem.Spacing.md) {
            // Main header row
            HStack {
                VStack(alignment: .leading, spacing: DesignSystem.Spacing.xs) {
                    Text(title)
                        .font(DesignSystem.Typography.displaySmall)
                        .foregroundColor(.primary)
                    
                    Text(subtitle)
                        .font(DesignSystem.Typography.headlineSmall)
                        .foregroundColor(.secondary)
                }
                
                Spacer()
                
                // Sales amount with currency
                if let amount = amount {
                    VStack(alignment: .trailing, spacing: DesignSystem.Spacing.xxs) {
                        Text(formatCurrency(amount))
                            .font(DesignSystem.Typography.displayMedium)
                            .foregroundColor(.primary)
                        
                        // Location count
                        Text("\(locationCount) active locations")
                            .font(DesignSystem.Typography.labelMedium)
                            .foregroundColor(.secondary)
                    }
                }
            }
            
            // Cache info and refresh button row
            HStack {
                // Cache status indicator
                if isFromCache {
                    IconLabel(iconName: "archivebox.fill", text: "From cache", color: .blue)
                } else {
                    IconLabel(iconName: "wifi", text: "Live data", color: .green)
                }
                
                // Last update timestamp
                if let lastUpdate = lastCacheUpdate {
                    Text("• Updated \(formatLastUpdate(lastUpdate))")
                        .font(DesignSystem.Typography.bodySmall)
                        .foregroundColor(.secondary)
                }
                
                Spacer()
                
                // Refresh button
                if let onRefresh = onRefresh {
                    Button(action: {
                        guard !isLoading else { return }
                        Task {
                            await onRefresh()
                        }
                    }) {
                        if isLoading {
                            ProgressView()
                                .scaleEffect(0.8)
                                .progressViewStyle(CircularProgressViewStyle(tint: .blue))
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .foregroundColor(.blue)
                        }
                    }
                    .disabled(isLoading)
                }
            }
        }
        .padding(DesignSystem.Spacing.lg)
        .background(Color(.systemBackground))
        .cornerRadius(12)
        .shadow(color: .black.opacity(0.1), radius: 8, x: 0, y: 4)
    }
    
    private func formatCurrency(_ amount: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = "EUR"
        formatter.maximumFractionDigits = 0
        
        if amount >= 1_000 {
            let kAmount = amount / 1_000
            return String(format: "%.1fK€", kAmount)
        } else {
            return formatter.string(from: NSNumber(value: amount)) ?? "€0"
        }
    }
    
    private func formatLastUpdate(_ date: Date) -> String {
        let now = Date()
        let timeInterval = now.timeIntervalSince(date)
        
        if timeInterval < 60 {
            return "just now"
        } else if timeInterval < 3600 {
            let minutes = Int(timeInterval / 60)
            return "\(minutes)m ago"
        } else if timeInterval < 86400 {
            let hours = Int(timeInterval / 3600)
            return "\(hours)h ago"
        } else {
            let days = Int(timeInterval / 86400)
            return "\(days)d ago"
        }
    }
}
*/

// MARK: - Trend Info Model

struct TrendInfo {
    let isPositive: Bool
    let percentage: Double
    let percentageText: String
    let difference: Double
}


