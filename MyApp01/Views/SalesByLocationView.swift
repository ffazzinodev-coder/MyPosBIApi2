import SwiftUI

// MARK: - Data Models
struct LocationSalesData: Identifiable, Hashable {
    let id = UUID()
    let locRef: String
    let name: String
    let revenue: Double
    let orders: Int
}

// MARK: - Main View
struct SalesByLocationView: View {
    let selectedDate: Date
    let configurationId: String
    let configurationName: String
    let orgIdentifier: String
    let locationData: [LocationSalesData]
    let totalRevenue: Double
    let totalOrders: Int
    let locationCount: Int
    
    @State private var searchText = ""
    @State private var sortOrder: SortOrder = .revenueDesc
    @Environment(\.dismiss) private var dismiss
    
    enum SortOrder: CaseIterable {
        case revenueDesc, revenueAsc, nameAsc, nameDesc, refAsc, refDesc
        
        var displayName: String {
            switch self {
            case .revenueDesc: return "Sales (High to Low)"
            case .revenueAsc: return "Sales (Low to High)"
            case .nameAsc: return "Name (A-Z)"
            case .nameDesc: return "Name (Z-A)"
            case .refAsc: return "Ref (A-Z)"
            case .refDesc: return "Ref (Z-A)"
            }
        }
    }
    
    var filteredAndSortedData: [LocationSalesData] {
        let filtered = locationData.filter { location in
            searchText.isEmpty || 
            location.name.localizedCaseInsensitiveContains(searchText) ||
            location.locRef.localizedCaseInsensitiveContains(searchText)
        }
        
        return filtered.sorted { first, second in
            switch sortOrder {
            case .revenueDesc:
                return first.revenue > second.revenue
            case .revenueAsc:
                return first.revenue < second.revenue
            case .nameAsc:
                return first.name < second.name
            case .nameDesc:
                return first.name > second.name
            case .refAsc:
                return first.locRef < second.locRef
            case .refDesc:
                return first.locRef > second.locRef
            }
        }
    }
    
    var body: some View {
        NavigationView {
            ZStack {
                // Background
                Color(.systemGroupedBackground)
                    .ignoresSafeArea()
                
                ScrollView {
                    VStack(spacing: 20) {
                        // Header Section
                        headerSection
                        
                        // Main Card with Search and List
                        mainCard
                    }
                    .padding(.bottom, 20)
                }
            }
            .navigationTitle("\(configurationName) (\(orgIdentifier))")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Close") {
                        dismiss()
                    }
                    .foregroundColor(.blue)
                }
                
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        ForEach(SortOrder.allCases, id: \.self) { order in
                            Button(order.displayName) { 
                                sortOrder = order 
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                            .foregroundColor(.blue)
                    }
                }
            }
        }
    }
    
    // MARK: - Header Section
    private var headerSection: some View {
        VStack(spacing: 16) {
            // Date and Summary
            VStack(spacing: 12) {
                Text(formattedDate)
                    .font(.headline)
                    .foregroundColor(.secondary)
                
                HStack(spacing: 16) {
                    Text(formatCurrency(totalRevenue))
                        .font(.largeTitle)
                        .fontWeight(.bold)
                        .foregroundColor(.primary)
                    
                    // Chart Button (placeholder for future implementation)
                    Button(action: {
                        // TODO: Implement chart functionality
                    }) {
                        Image(systemName: "chart.line.uptrend.xyaxis")
                            .font(.system(size: 24, weight: .medium))
                            .foregroundColor(.orange)
                            .frame(width: 40, height: 40)
                            .background(Color.orange.opacity(0.1))
                            .cornerRadius(8)
                    }
                    .buttonStyle(.plain)
                }
                
                HStack(spacing: 16) {
                    // Total Locations
                    VStack(spacing: 4) {
                        Text("\(locationCount)")
                            .font(.title2)
                            .fontWeight(.bold)
                            .foregroundColor(.primary)
                        
                        Text("Total Locations")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(12)
                    .background(Color.blue.opacity(0.1))
                    .cornerRadius(8)
                    
                    // Total Tickets
                    VStack(spacing: 4) {
                        Text("\(totalOrders)")
                            .font(.title2)
                            .fontWeight(.bold)
                            .foregroundColor(.primary)
                        
                        Text("Total Tickets")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(12)
                    .background(Color.orange.opacity(0.1))
                    .cornerRadius(8)
                }
            }
            
        }
        .padding(20)
        .background(Color(.systemBackground))
    }
    
    private var mainCard: some View {
        VStack(spacing: 16) {
            // Search Bar
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)
                
                TextField("Search by name or reference...", text: $searchText)
                    .textFieldStyle(PlainTextFieldStyle())
                
                if !searchText.isEmpty {
                    Button(action: { searchText = "" }) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                    }
                }
            }
            .padding(12)
            .background(Color(.systemGray6))
            .cornerRadius(8)
            
            // Table Header
            HStack(spacing: 16) {
                Text("Location")
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundColor(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                
                Text("Sales")
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundColor(.primary)
                    .frame(width: 120, alignment: .trailing)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color(.systemGray5))
            .cornerRadius(8)
            
            // Content
            if filteredAndSortedData.isEmpty {
                emptyStateView
            } else {
                locationTableView
                    .frame(maxHeight: 400)
            }
        }
        .padding(20)
        .background(Color(.systemBackground))
        .cornerRadius(12)
        .shadow(color: .black.opacity(0.1), radius: 8, x: 0, y: 4)
        .padding(.horizontal, 20)
    }
    
    // MARK: - Location Table View
    private var locationTableView: some View {
        ScrollView {
            LazyVStack(spacing: 1) {
                ForEach(filteredAndSortedData, id: \.locRef) { location in
                    NavigationLink(destination: LocationTicketsView(
                        configurationId: configurationId,
                        date: selectedDate,
                        locRef: location.locRef,
                        locationName: location.name
                    )) {
                        SalesLocationRow(location: location)
                    }
                    .buttonStyle(PlainButtonStyle())
                }
            }
        }
        .background(Color(.systemGray6))
        .cornerRadius(8)
    }
    
    // MARK: - Empty State View
    private var emptyStateView: some View {
        VStack(spacing: 16) {
            Image(systemName: "building.2")
                .font(.system(size: 60))
                .foregroundColor(.secondary)
            
            Text(searchText.isEmpty ? "No location data available" : "No locations found")
                .font(.headline)
                .foregroundColor(.primary)
            
            Text(searchText.isEmpty ? "Try refreshing the data" : "Try adjusting your search")
                .font(.body)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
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
}

// MARK: - Sales Location Row
struct SalesLocationRow: View {
    let location: LocationSalesData
    
    var body: some View {
        HStack(spacing: 16) {
            // Location Info (flexible width)
            VStack(alignment: .leading, spacing: 2) {
                Text(location.name.isEmpty ? "Unknown Location" : location.name)
                    .font(.body)
                    .fontWeight(.medium)
                    .foregroundColor(.primary)
                    .lineLimit(1)
                
                Text("Ref: \(location.locRef)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            
            // Sales Amount (fixed width, aligned with header)
            Text(formatCurrency(location.revenue))
                .font(.body)
                .fontWeight(.semibold)
                .foregroundColor(location.revenue > 0 ? .primary : .secondary)
                .frame(width: 120, alignment: .trailing)
                .lineLimit(1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color(.systemBackground))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(location.name), Reference \(location.locRef), Sales \(formatCurrency(location.revenue))")
        .accessibilityHint("Tap to view detailed ticket information")
        .accessibilityAddTraits(.isButton)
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
}

#Preview {
    SalesByLocationView(
        selectedDate: Date(),
        configurationId: "test",
        configurationName: "BKRI",
        orgIdentifier: "QSR",
        locationData: [
            LocationSalesData(locRef: "33004", name: "OBK Torino Area 12", revenue: 17400, orders: 150),
            LocationSalesData(locRef: "33248", name: "OBK Olgiate Comasco", revenue: 15800, orders: 120),
            LocationSalesData(locRef: "24890", name: "OBK Bassano del Grappa", revenue: 9300, orders: 85)
        ],
        totalRevenue: 701700,
        totalOrders: 50752,
        locationCount: 152
    )
}
