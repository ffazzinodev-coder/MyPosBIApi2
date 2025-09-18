//
//  LocationBreakdownView.swift
//  FabioAppBI
//
//  Created by Fabio on 20/08/2025.
//

import SwiftUI
import Foundation

struct LocationBreakdownView: View {
    let locationData: [DailySalesCacheByLocRef]
    let selectedDate: Date
    let configuration: BIAPIConfiguration
    let tokenService: BIAPITokenService
    let onBack: () -> Void
    
    @State private var dragOffset: CGFloat = 0
    @State private var isAnimating = false
    @State private var selectedLocation: DailySalesCacheByLocRef? = nil
    @State private var showingTicketDetail = false
    
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSystem.Spacing.sm) {
            // Header Section - More compact
            LocationBreakdownHeader(
                title: "Sales by Location",
                subtitle: formattedDate,
                locationCount: locationData.first?.getLocationCount() ?? 0,
                totalSales: totalSales,
                onBack: onBack
            )
            
            // Content Section - Expanded to fill remaining space
            if locationData.isEmpty {
                EmptyLocationView()
                    .frame(maxHeight: .infinity)
            } else {
                LocationBreakdownTable(
                    locationData: locationData,
                    selectedDate: selectedDate,
                    onLocationTapped: { location in
                        selectedLocation = location
                        showingTicketDetail = true
                    }
                )
                .frame(maxHeight: .infinity)
            }
        }
        .prominentCardStyle()
        .offset(x: dragOffset)
        .gesture(
            DragGesture()
                .onChanged { value in
                    // Only track positive (left to right) drag movements
                    if value.translation.width > 0 && !isAnimating {
                        dragOffset = min(value.translation.width * 0.3, 50) // Damped movement with max offset
                    }
                }
                .onEnded { value in
                    // Don't process if animation is in progress
                    guard !isAnimating else { return }
                    
                    // Swipe left to right (positive translation.width) with threshold
                    if value.translation.width > 100 || value.velocity.width > 500 {
                        isAnimating = true
                        withAnimation(DesignSystem.Animation.smooth) {
                            onBack()
                        }
                        // Reset animation flag after animation completes
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                            isAnimating = false
                        }
                    } else {
                        // Reset position if threshold not met
                        withAnimation(DesignSystem.Animation.standard) {
                            dragOffset = 0
                        }
                    }
                }
        )
        .fullScreenCover(item: $selectedLocation) { location in
            TicketDetailView(
                location: location,
                selectedDate: selectedDate,
                configuration: configuration,
                tokenService: tokenService,
                onDismiss: {
                    selectedLocation = nil
                    showingTicketDetail = false
                }
            )
        }
    }
    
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
    
    private var totalSales: Double {
        locationData.first?.getTotalSales() ?? 0.0
    }
}

// MARK: - Location Breakdown Header

struct LocationBreakdownHeader: View {
    let title: String
    let subtitle: String
    let locationCount: Int
    let totalSales: Double
    let onBack: () -> Void
    
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSystem.Spacing.xs) {
            // Ultra-compact header with title and total aligned at top
            HStack(alignment: .top, spacing: DesignSystem.Spacing.md) {
                // Title and subtitle on left
                VStack(alignment: .leading, spacing: DesignSystem.Spacing.xxs) {
                    Text(title)
                        .font(DesignSystem.Typography.headlineLarge)
                        .foregroundColor(.primary)
                    
                    Text(subtitle)
                        .font(DesignSystem.Typography.labelLarge)
                        .foregroundColor(.secondary)
                }
                
                Spacer()
                
                // Sales total on right
                VStack(alignment: .trailing, spacing: DesignSystem.Spacing.xxs) {
                    Text(formatCurrency(totalSales))
                        .font(DesignSystem.Typography.headlineLarge)
                        .foregroundColor(.primary)
                    
                    Text("\(locationCount) locations")
                        .font(DesignSystem.Typography.labelMedium)
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding(.horizontal, DesignSystem.Spacing.md)
        .padding(.vertical, DesignSystem.Spacing.xs)
        .background(Color(.systemGray6))
    }
    
    private func formatCurrency(_ amount: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = "EUR"
        formatter.maximumFractionDigits = 0
        
        // For amounts >= 1,000, show in K€ format
        if amount >= 1_000 {
            let kAmount = amount / 1_000
            return String(format: "%.1fK€", kAmount)
        } else {
            return formatter.string(from: NSNumber(value: amount)) ?? "€0"
        }
    }
}

// MARK: - Location Breakdown Table

struct LocationBreakdownTable: View {
    let locationData: [DailySalesCacheByLocRef]
    let selectedDate: Date
    let onLocationTapped: (DailySalesCacheByLocRef) -> Void
    
    private var maxSales: Double {
        // Get the highest sales amount from the sorted data (first element after sorting)
        locationData.first?.extractLocationData().first?.salesAmount ?? 1.0
    }
    
    // Dynamic height calculation based on number of records - optimized for maximum screen usage
    private var maxTableHeight: CGFloat {
        // Remove fixed height constraint and let it expand to fill available space
        return .infinity
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // Table Header - More compact
            LocationTableHeader()
            
            // Table Content in ScrollView - Optimized with LazyVStack for performance
            ScrollView {
                LazyVStack(spacing: 0, pinnedViews: []) {
                    ForEach(Array(locationData.first?.extractLocationData().enumerated() ?? [].enumerated()), id: \.element.locRef) { index, location in
                        LocationTableRow(
                            location: location,
                            isEven: index % 2 == 0,
                            maxSales: maxSales,
                            selectedDate: selectedDate,
                            onTapped: {
                                // Create a proper DailySalesCacheByLocRef with the correct data
                                // We need to create a new apiResponse with only the clicked location
                                var singleLocationApiResponse = locationData.first?.apiResponse ?? [:]
                                if let dailyTotals = singleLocationApiResponse["dailyTotals"] as? [[String: Any]] {
                                    // Filter to only include the clicked location
                                    let filteredTotals = dailyTotals.filter { total in
                                        if let totalLocRef = total["locRef"] as? String {
                                            return totalLocRef == location.locRef
                                        }
                                        return false
                                    }
                                    singleLocationApiResponse["dailyTotals"] = filteredTotals
                                }
                                
                                let mockCacheEntry = DailySalesCacheByLocRef(
                                    orgIdentifier: locationData.first?.orgIdentifier ?? "",
                                    businessDate: selectedDate,
                                    configurationId: locationData.first?.configurationId ?? UUID(),
                                    apiResponse: singleLocationApiResponse
                                )
                                onLocationTapped(mockCacheEntry)
                            }
                        )
                        .onAppear {
                            // Optional: Implement pagination logic here if needed for very large datasets
                        }
                    }
                }
                .padding(.bottom, DesignSystem.Spacing.sm)
            }
            .frame(maxHeight: maxTableHeight)
        }
        .background(
            RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.medium)
                .fill(Color(.systemBackground))
                .shadow(
                    color: DesignSystem.Shadow.medium.color,
                    radius: DesignSystem.Shadow.medium.radius,
                    x: DesignSystem.Shadow.medium.offset.width,
                    y: DesignSystem.Shadow.medium.offset.height
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.medium)
                .stroke(Color(.systemGray5), lineWidth: 0.5)
        )
    }
}

// MARK: - Table Header

struct LocationTableHeader: View {
    var body: some View {
        HStack {
            Text("Location")
                .font(DesignSystem.Typography.headlineSmall)
                .foregroundColor(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
            
            Text("Ref")
                .font(DesignSystem.Typography.headlineSmall)
                .foregroundColor(.secondary)
                .frame(width: 60, alignment: .center)
            
            Text("Sales")
                .font(DesignSystem.Typography.headlineSmall)
                .foregroundColor(.primary)
                .frame(width: 80, alignment: .trailing)
        }
        .padding(.horizontal, DesignSystem.Spacing.md)
        .padding(.vertical, DesignSystem.Spacing.sm)
        .background(Color(.systemGray6))
        .cornerRadius(DesignSystem.CornerRadius.medium, corners: [.topLeft, .topRight])
        .overlay(
            Rectangle()
                .stroke(Color(.systemGray4), lineWidth: 0.5)
                .cornerRadius(DesignSystem.CornerRadius.medium, corners: [.topLeft, .topRight])
        )
    }
}

// MARK: - Table Row

struct LocationTableRow: View {
    let location: LocationData
    let isEven: Bool
    let maxSales: Double
    let selectedDate: Date
    let onTapped: () -> Void
    
    var body: some View {
        Button(action: onTapped) {
            HStack {
                // Location Name with sales indicator bar
            VStack(alignment: .leading, spacing: DesignSystem.Spacing.xxs) {
                Text(displayLocationName)
                    .font(DesignSystem.Typography.bodyMedium)
                    .foregroundColor(.primary)
                    .lineLimit(1)
                
                // Sales indicator bar
                GeometryReader { geometry in
                    let barWidth = CGFloat(location.salesAmount / maxSales) * geometry.size.width
                    
                    ZStack(alignment: .leading) {
                        Rectangle()
                            .fill(Color(.systemGray5))
                            .frame(height: 3)
                        
                        Rectangle()
                            .fill(LinearGradient(
                                gradient: Gradient(colors: [
                                    Color.accentColor,
                                    Color.accentColor.opacity(0.7)
                                ]),
                                startPoint: .leading,
                                endPoint: .trailing
                            ))
                            .frame(width: barWidth, height: 3)
                            .animation(DesignSystem.Animation.smooth, value: barWidth)
                    }
                    .cornerRadius(1.5)
                }
                .frame(height: 3)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            
            // Location Reference
            Text(location.locRef)
                .font(DesignSystem.Typography.labelLarge)
                .foregroundColor(.secondary)
                .frame(width: 60, alignment: .center)
            
            // Sales Amount
            Text(formatCurrency(location.salesAmount))
                .font(DesignSystem.Typography.bodyMedium)
                .fontWeight(.semibold)
                .foregroundColor(.primary)
                .frame(width: 80, alignment: .trailing)
            }
            .padding(.horizontal, DesignSystem.Spacing.md)
            .padding(.vertical, DesignSystem.Spacing.xs)
            .background(
                RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.small)
                    .fill(isEven ? Color(.systemBackground) : Color(.systemGray6).opacity(0.3))
            )
            .overlay(
                RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.small)
                    .stroke(Color(.systemGray5).opacity(0.3), lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Location \(displayLocationName)")
        .accessibilityHint("Tap to view ticket details")
    }
    
    private var displayLocationName: String {
        if !location.locationName.isEmpty {
            return location.locationName
        } else {
            return location.locRef
        }
    }
    
    private func formatCurrency(_ amount: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = "EUR"
        formatter.maximumFractionDigits = 0
        
        // For smaller amounts, show full currency
        if amount < 1_000 {
            return formatter.string(from: NSNumber(value: amount)) ?? "€0"
        } else {
            // For larger amounts, show in K€ format
            let kAmount = amount / 1_000
            if kAmount < 10 {
                return String(format: "%.1fK€", kAmount)
            } else {
                return "\(Int(kAmount))K€"
            }
        }
    }
}

// MARK: - Empty Location View

struct EmptyLocationView: View {
    var body: some View {
        VStack(spacing: DesignSystem.Spacing.lg) {
            Image(systemName: "building.2")
                .font(.system(size: 40))
                .foregroundColor(.secondary)
            
            Text("No Location Data")
                .font(DesignSystem.Typography.headlineLarge)
                .foregroundColor(.primary)
            
            Text("No sales data available by location for this date")
                .font(DesignSystem.Typography.bodyMedium)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.vertical, DesignSystem.Spacing.xxxl)
    }
}

// MARK: - Helper Extension for Rounded Corners

extension View {
    func cornerRadius(_ radius: CGFloat, corners: UIRectCorner) -> some View {
        clipShape(RoundedCorner(radius: radius, corners: corners))
    }
}

struct RoundedCorner: Shape {
    var radius: CGFloat = .infinity
    var corners: UIRectCorner = .allCorners

    func path(in rect: CGRect) -> Path {
        let path = UIBezierPath(
            roundedRect: rect,
            byRoundingCorners: corners,
            cornerRadii: CGSize(width: radius, height: radius)
        )
        return Path(path.cgPath)
    }
}

