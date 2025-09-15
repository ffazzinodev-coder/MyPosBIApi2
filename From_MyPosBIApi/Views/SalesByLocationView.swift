import SwiftUI
import Foundation
import Supabase

struct SalesByLocationView: View {
    let salesData: DailySalesData?
    let selectedDate: Date
    let isFromCache: Bool
    let lastCacheUpdate: Date?
    let locationCount: Int
    let onRefresh: (() async -> Void)?
    let salesDataService: SalesDataService
    let configuration: BIAPIConfiguration?
    let userProfileService: UserProfileService
    @Environment(\.dismiss) private var dismiss
    
    // Create ticket service for sync operations
    private var ticketService: TicketDataService {
        TicketDataService(tokenService: salesDataService.tokenService)
    }
    
    @State private var locationData: [LocationData] = []
    @State private var isLoadingLocationData = false
    @State private var searchText = ""
    @State private var sortOrder: SortOrder = .salesDesc
    @State private var selectedLocation: LocationData?
    @State private var totalTicketCount: Int = 0
    @State private var showingHourlyChart = false
    @State private var allLocationGuestChecks: [GuestCheck] = []
    @State private var isLoadingChartData = false
    @State private var progressCompleted: Int = 0
    @State private var progressTotal: Int = 0
    @State private var showingProgress: Bool = false
    
    enum SortOrder {
        case salesDesc, salesAsc, nameAsc, nameDesc, refAsc, refDesc
    }
    
    var filteredAndSortedData: [LocationData] {
        let filtered = locationData.filter { location in
            searchText.isEmpty || 
            location.locationName.localizedCaseInsensitiveContains(searchText) ||
            location.locRef.localizedCaseInsensitiveContains(searchText)
        }
        
        return filtered.sorted { first, second in
            switch sortOrder {
            case .salesDesc:
                return first.salesAmount > second.salesAmount
            case .salesAsc:
                return first.salesAmount < second.salesAmount
            case .nameAsc:
                return first.locationName < second.locationName
            case .nameDesc:
                return first.locationName > second.locationName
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
                    VStack(spacing: DesignSystem.Spacing.lg) {
                        // Header Section
                        headerSection
                        
                        // Progress Bar (when loading locations)
                        if showingProgress {
                            progressBarView
                        }
                        
                        // Main Card with Search and List
                        mainCard
                    }
                    .padding(.bottom, DesignSystem.Spacing.xl)
                }
            }
            .navigationTitle("Sales by Location")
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
                        Button("Sales (High to Low)") { sortOrder = .salesDesc }
                        Button("Sales (Low to High)") { sortOrder = .salesAsc }
                        Button("Name (A-Z)") { sortOrder = .nameAsc }
                        Button("Name (Z-A)") { sortOrder = .nameDesc }
                        Button("Ref (A-Z)") { sortOrder = .refAsc }
                        Button("Ref (Z-A)") { sortOrder = .refDesc }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                            .foregroundColor(.blue)
                    }
                }
            }
        }
        .task {
            await loadLocationData()
        }
        .onChange(of: selectedDate) { oldValue, newValue in
            Task<Void, Never> {
                await loadLocationData()
            }
        }
        .onChange(of: salesData?.totalSales) { oldValue, newValue in
            Task<Void, Never> {
                await loadLocationData()
            }
        }
        .fullScreenCover(item: $selectedLocation) { location in
            if let configuration = configuration {
                // Create a proper DailySalesCacheByLocRef with the selected location data
                let locationCache = DailySalesCacheByLocRef(
                    orgIdentifier: configuration.orgIdentifier,
                    businessDate: selectedDate,
                    configurationId: configuration.id,
                    apiResponse: [
                        "dailyTotals": [
                            [
                                "locRef": location.locRef,
                                "locationName": location.locationName,
                                "revenueCenters": [["netSlsTtl": location.salesAmount]]
                            ]
                        ]
                    ]
                )
                
                TicketDetailView(
                    location: locationCache,
                    selectedDate: selectedDate,
                    configuration: configuration,
                    tokenService: salesDataService.tokenService,
                    onDismiss: {
                        selectedLocation = nil
                    }
                )
            }
        }
        .sheet(isPresented: $showingHourlyChart) {
            HourlySalesChartView(
                guestChecks: allLocationGuestChecks,
                locationName: "All Locations",
                selectedDate: selectedDate,
                isPresented: $showingHourlyChart,
                totalLocations: locationData.count
            )
        }
    }
    
    // MARK: - Header Section
    
    private var headerSection: some View {
        VStack(spacing: DesignSystem.Spacing.lg) {
            // Date and Summary
            VStack(spacing: DesignSystem.Spacing.md) {
                Text(formattedDate)
                    .font(DesignSystem.Typography.headlineMedium)
                    .foregroundColor(.secondary)
                
                if let salesData = salesData {
                    HStack(spacing: DesignSystem.Spacing.md) {
                        Text(formatCurrency(salesData.totalSales))
                            .font(DesignSystem.Typography.displayLarge)
                            .fontWeight(.bold)
                            .foregroundColor(.primary)
                        
                        // Chart Button - Show hourly sales for all locations (cached data only)
                        Button(action: {
                            Task {
                                await showChartWithCachedData()
                            }
                        }) {
                            Group {
                                if isLoadingChartData {
                                    ProgressView()
                                        .scaleEffect(0.8)
                                        .progressViewStyle(CircularProgressViewStyle(tint: .orange))
                                } else {
                                    Image(systemName: "chart.line.uptrend.xyaxis")
                                        .font(.system(size: 24, weight: .medium))
                                }
                            }
                            .foregroundColor(.orange)
                            .frame(width: 40, height: 40)
                            .background(Color.orange.opacity(0.1))
                            .cornerRadius(8)
                        }
                        .buttonStyle(.plain)
                        .disabled(isLoadingChartData)
                    }
                }
                
                HStack(spacing: DesignSystem.Spacing.md) {
                    // Total Locations
                    VStack(spacing: DesignSystem.Spacing.xs) {
                        Text("\(locationCount)")
                            .font(DesignSystem.Typography.headlineMedium)
                            .fontWeight(.bold)
                            .foregroundColor(.primary)
                        
                        Text("Total Locations")
                            .font(DesignSystem.Typography.bodySmall)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(DesignSystem.Spacing.md)
                    .background(Color.blue.opacity(0.1))
                    .cornerRadius(8)
                    
                    // Total Tickets
                    VStack(spacing: DesignSystem.Spacing.xs) {
                        Text("\(totalTicketCount)")
                            .font(DesignSystem.Typography.headlineMedium)
                            .fontWeight(.bold)
                            .foregroundColor(.primary)
                        
                        Text("Total Tickets")
                            .font(DesignSystem.Typography.bodySmall)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(DesignSystem.Spacing.md)
                    .background(Color.orange.opacity(0.1))
                    .cornerRadius(8)
                }
            }
            
            // Cache Status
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
                        Task {
                            await onRefresh()
                            await loadLocationData()
                        }
                    }) {
                        Image(systemName: "arrow.clockwise")
                            .foregroundColor(.blue)
                    }
                }
            }
            .padding(.horizontal, DesignSystem.Spacing.md)
            
        }
        .padding(DesignSystem.Spacing.lg)
        .background(Color(.systemBackground))
    }
    
    private var mainCard: some View {
        VStack(spacing: DesignSystem.Spacing.lg) {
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
            .padding(DesignSystem.Spacing.md)
            .background(Color(.systemGray6))
            .cornerRadius(8)
            
            // Table Header
            HStack(spacing: DesignSystem.Spacing.md) {
                // Location Header (flexible width)
                Text("Location")
                    .font(DesignSystem.Typography.bodySmall)
                    .fontWeight(.semibold)
                    .foregroundColor(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                
                // Sales Header (fixed width, matching rows)
                Text("Sales")
                    .font(DesignSystem.Typography.bodySmall)
                    .fontWeight(.semibold)
                    .foregroundColor(.primary)
                    .frame(width: 120, alignment: .trailing) // Increased width for better currency display
            }
            .padding(.horizontal, DesignSystem.Spacing.lg) // Match row padding exactly
            .padding(.vertical, DesignSystem.Spacing.sm) // Slightly more padding for header prominence
            .background(Color(.systemGray5))
            .cornerRadius(8)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Table header: Location and Sales columns")
            .accessibilityAddTraits(.isHeader)
            
            // Content
            if isLoadingLocationData {
                loadingView
            } else if filteredAndSortedData.isEmpty {
                emptyStateView
            } else {
                // Direct table view without extra ScrollView wrapper to maintain alignment
                locationTableView
                    .frame(maxHeight: 400)
            }
        }
        .padding(DesignSystem.Spacing.lg)
        .background(Color(.systemBackground))
        .cornerRadius(12)
        .shadow(color: .black.opacity(0.1), radius: 8, x: 0, y: 4)
        .padding(.horizontal, DesignSystem.Spacing.lg)
    }
    
    // MARK: - Location Table View
    
    private var locationTableView: some View {
        ScrollView {
            LazyVStack(spacing: 1) {
                ForEach(filteredAndSortedData, id: \.locRef) { location in
                    SalesLocationRow(location: location)
                        .onTapGesture {
                            print("🔍 [SalesByLocationView] Location selected: \(location.locationName) (Ref: \(location.locRef))")
                            selectedLocation = location
                        }
                }
            }
        }
        .background(Color(.systemGray6))
        .cornerRadius(8)
    }
    
    // MARK: - Loading View
    
    private var loadingView: some View {
        VStack(spacing: DesignSystem.Spacing.lg) {
            ProgressView()
                .scaleEffect(1.2)
            
            Text("Loading location data...")
                .font(DesignSystem.Typography.bodyMedium)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(DesignSystem.Spacing.xl)
    }
    
    // MARK: - Empty State View
    
    private var emptyStateView: some View {
        VStack(spacing: DesignSystem.Spacing.lg) {
            Image(systemName: "building.2")
                .font(.system(size: 60))
                .foregroundColor(.secondary)
            
            Text(searchText.isEmpty ? "No location data available" : "No locations found")
                .font(DesignSystem.Typography.headlineMedium)
                .foregroundColor(.primary)
            
            Text(searchText.isEmpty ? "Try refreshing the data" : "Try adjusting your search")
                .font(DesignSystem.Typography.bodyMedium)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(DesignSystem.Spacing.xl)
    }
    
    // MARK: - Progress Bar
    
    private var progressBarView: some View {
        VStack(spacing: DesignSystem.Spacing.sm) {
            HStack {
                Text("Processing Locations")
                    .font(DesignSystem.Typography.bodyMedium)
                    .foregroundColor(.secondary)
                
                Spacer()
                
                Text("\(progressCompleted) / \(progressTotal)")
                    .font(DesignSystem.Typography.bodySmall)
                    .foregroundColor(.secondary)
                    .monospacedDigit()
            }
            
            ProgressView(value: Double(progressCompleted), total: Double(progressTotal))
                .progressViewStyle(LinearProgressViewStyle())
                .animation(.easeInOut(duration: 0.3), value: progressCompleted)
        }
        .padding(.horizontal, DesignSystem.Spacing.lg)
        .padding(.vertical, DesignSystem.Spacing.md)
        .background(Color(.systemBackground))
        .cornerRadius(12)
        .shadow(color: .black.opacity(0.05), radius: 8, x: 0, y: 2)
        .padding(.horizontal, DesignSystem.Spacing.md)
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
    
    private func loadLocationData() async {
        guard let configuration = configuration else { return }
        
        isLoadingLocationData = true
        
        // Prima controlla se abbiamo dati aggiornati per questa data
        let cacheData = await salesDataService.getLocationBreakdown(
            for: selectedDate,
            configuration: configuration
        )
        
        // Se non ci sono dati in cache per questa data, mostra stato vuoto
        // NO automatic API calls - user must press refresh button
        if cacheData.isEmpty {
            print("📦 [LOCATION_VIEW] No cached data found - showing empty state (use refresh button for API data)")
            await MainActor.run {
                locationData = []
                totalTicketCount = 0
                isLoadingLocationData = false
            }
        } else {
            await MainActor.run {
                // Extract LocationData from cache
                if let firstCache = cacheData.first {
                    locationData = firstCache.extractLocationData()
                    totalTicketCount = firstCache.getTotalTicketCount()
                } else {
                    locationData = []
                    totalTicketCount = 0
                }
                isLoadingLocationData = false
            }
        }
    }


    
    private func showChartWithCachedData() async {
        guard let configuration = configuration else { return }
        
        await MainActor.run {
            isLoadingChartData = true
        }
        
        print("🚀 [CACHED_CHART] Starting FAST cached chart (hybrid cache)")
        let startTime = CFAbsoluteTimeGetCurrent()
        
        // Get all location references quickly
        let allLocRefs = await getAllLocRefsFromCache(orgIdentifier: configuration.orgIdentifier)
        
        guard !allLocRefs.isEmpty else {
            await MainActor.run {
                isLoadingChartData = false
            }
            return
        }
        
        
        // Use HYBRID cache if available for super-fast lookup
        var allGuestChecks: [GuestCheck] = []
        
        if configuration.useHybridCache {
            // Try hybrid cache first (local + Supabase fallback)
            let hybridResults = await ticketService.cacheService.getGuestChecksForAllLocationsHybrid(
                orgIdentifier: configuration.orgIdentifier,
                locRefs: allLocRefs,
                busDt: selectedDate
            )
            
            for (_, guestChecks) in hybridResults {
                allGuestChecks.append(contentsOf: guestChecks)
            }
            
            print("🚀 [CACHED_CHART] Hybrid cache loaded \(allGuestChecks.count) guest checks from \(hybridResults.count) locations")
        } else {
            // Fallback to standard Supabase cache
            let cacheResults = await ticketService.cacheService.getGuestChecksForAllLocations(
                orgIdentifier: configuration.orgIdentifier,
                locRefs: allLocRefs,
                busDt: selectedDate
            )
            
            for (_, guestChecks) in cacheResults {
                allGuestChecks.append(contentsOf: guestChecks)
            }
            
            print("🚀 [CACHED_CHART] Standard cache loaded \(allGuestChecks.count) guest checks from \(cacheResults.count) locations")
        }
        
        let totalTime = CFAbsoluteTimeGetCurrent() - startTime
        print("🚀 [CACHED_CHART] COMPLETE: \(allGuestChecks.count) cached guest checks loaded in \(String(format: "%.3f", totalTime))s")
        
        await MainActor.run {
            allLocationGuestChecks = allGuestChecks
            isLoadingChartData = false
            showingHourlyChart = true
        }
    }
    
    private func loadAllLocationGuestChecks() async {
        guard let configuration = configuration else { return }
        
        // Solution B: Auto-load locationData if empty
        if locationData.isEmpty {
            print("🚀 [Chart] LocationData is empty, loading it first...")
            await loadLocationData()
            
            // After loading, check if we now have location data
            if locationData.isEmpty {
                print("🚀 [Chart] Still no locationData available after loading, aborting chart load")
                return
            }
        }
        
        // Get all location references from current location data
        let locRefs = locationData.map { $0.locRef }
        
        print("🚀 [Chart] OPTIMIZED: Loading guest checks for \(locRefs.count) locations with SINGLE QUERY")
        let startTime = CFAbsoluteTimeGetCurrent()
        
        // SINGLE OPTIMIZED QUERY instead of 142 separate queries!
        let guestChecksByLocation = await ticketService.cacheService.getGuestChecksForAllLocations(
            orgIdentifier: configuration.orgIdentifier,
            locRefs: locRefs,
            busDt: selectedDate
        )
        
        // Aggregate all guest checks from all locations
        var allChecks: [GuestCheck] = []
        for (_, guestChecks) in guestChecksByLocation {
            allChecks.append(contentsOf: guestChecks)
        }
        
        let totalTime = CFAbsoluteTimeGetCurrent() - startTime
        print("🚀 [Chart] OPTIMIZED: Total \(allChecks.count) checks loaded in \(String(format: "%.2f", totalTime))s")
        
        await MainActor.run {
            allLocationGuestChecks = allChecks
        }
    }
    
    private func getAllLocRefsFromCache(orgIdentifier: String) async -> [String] {
        // Use the public method from salesDataService
        let cachedData = await salesDataService.getLocationBreakdown(
            for: selectedDate,
            configuration: configuration ?? BIAPIConfiguration(
                configurationName: "Default",
                baseURL: "",
                orgIdentifier: orgIdentifier,
                authURL: "",
                clientId: "",
                locRefBlacklist: []
            )
        )
        
        // Extract unique loc_refs from cached data
        let allLocationData = cachedData.flatMap { $0.extractLocationData() }
        let locRefs = Set(allLocationData.map { $0.locRef })
        return Array(locRefs).sorted()
    }
}



// MARK: - Sales Location Row

struct SalesLocationRow: View {
    let location: LocationData
    
    var body: some View {
        HStack(spacing: DesignSystem.Spacing.md) {
            // Location Info (flexible width)
            VStack(alignment: .leading, spacing: 2) {
                Text(location.locationName.isEmpty ? "Unknown Location" : location.locationName)
                    .font(DesignSystem.Typography.bodySmall)
                    .fontWeight(.medium)
                    .foregroundColor(.primary)
                    .lineLimit(1)
                
                Text("Ref: \(location.locRef)")
                    .font(DesignSystem.Typography.labelSmall)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            
            // Sales Amount (fixed width, aligned with header)
            Text(formatCurrency(location.salesAmount))
                .font(DesignSystem.Typography.bodySmall)
                .fontWeight(.semibold)
                .foregroundColor(location.salesAmount > 0 ? .primary : .secondary)
                .frame(width: 120, alignment: .trailing) // Match header width exactly
                .lineLimit(1)
        }
        .padding(.horizontal, DesignSystem.Spacing.lg) // Match header padding exactly
        .padding(.vertical, DesignSystem.Spacing.sm) // Consistent vertical padding
        .background(Color(.systemBackground))
        .contentShape(Rectangle()) // Make entire row tappable
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(location.locationName), Reference \(location.locRef), Sales \(formatCurrency(location.salesAmount))")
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
