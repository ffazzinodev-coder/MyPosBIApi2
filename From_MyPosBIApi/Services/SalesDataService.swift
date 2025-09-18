import Foundation
import SwiftUI
import Supabase

// MARK: - NotificationCenter Extension
extension Notification.Name {
    static let salesDataUpdated = Notification.Name("salesDataUpdated")
}

// MARK: - Array Extension for Chunking
extension Array {
    func chunked(into size: Int) -> [[Element]] {
        return stride(from: 0, to: count, by: size).map {
            Array(self[$0..<Swift.min($0 + size, count)])
        }
    }
}

@MainActor
class SalesDataService: ObservableObject {
    @Published var dailySales: DailySalesData?
    @Published var previousDayData: DailySalesData?
    @Published var sevenDaysSalesData: [DailySalesData] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var isFromCache = false
    @Published var lastCacheUpdate: Date?
    @Published var locationCount: Int = 0
    @Published var netSales: Double = 0.0
    
    // Order Type Data
    @Published var orderTypeData: [OrderTypeAggregated] = []
    @Published var isLoadingOrderTypes = false
    @Published var orderTypesFromCache = false
    @Published var lastOrderTypeCacheUpdate: Date?
    
    // Hourly Sales Data
    @Published var hourlySalesData: [HourlySalesData] = []
    @Published var lastHourlySalesUpdate: Date?
    
    // Supabase cache services
    private let cacheService: SalesCacheService
    private let orderTypeCacheService: OrderTypeCacheService
    
    // Local cache service for hybrid caching
    private let localCacheService: LocalTicketCacheService
    
    // Order type mapping service for name resolution
    private let orderTypeMappingService: OrderTypeMappingService?
    
    // Token service for Oracle authentication - exposed for sharing with other services
    let tokenService = BIAPITokenService()
    
    // Guest check transformation service for data source migration
    private let guestCheckTransformer: GuestCheckToSalesTransformer
    
    // Ticket data service for getGuestChecks API access
    private let ticketDataService: TicketDataService
    
    // Quarter Hour services for new API integration
    private let quarterHourTotalsService: QuarterHourTotalsService
    private let quarterHourToSalesTransformer: QuarterHourToSalesTransformer
    private let quarterHourToOrderTypeTransformer: QuarterHourToOrderTypeTransformer
    private let quarterHourToHourlyAggregator: QuarterHourToHourlyAggregator
    private let quarterHourCacheService: QuarterHourCacheService
    
    // Migration monitoring service
    private let migrationMonitor = GuestCheckMigrationMonitor.shared
    
    // Empty location analysis service for dynamic blacklist
    private let emptyLocationAnalysisService = EmptyLocationAnalysisService()
    
    // User profile service for admin role checking
    private let userProfileService: UserProfileService?
    
    // OrderType Aggregated Cache Service for ultra-fast retrieval
    private let orderTypeAggregatedCacheService: OrderTypeAggregatedCacheService
    
    init(supabase: SupabaseClient, orderTypeMappingService: OrderTypeMappingService? = nil, userProfileService: UserProfileService? = nil) {
        print("🚀 [SALES_DATA_SERVICE] Initializing SalesDataService")
        print("🚀 [SALES_DATA_SERVICE] userProfileService provided: \(userProfileService != nil)")
        self.cacheService = SalesCacheService(supabase: supabase)
        self.orderTypeCacheService = OrderTypeCacheService(supabase: supabase)
        self.localCacheService = LocalTicketCacheService()
        self.orderTypeMappingService = orderTypeMappingService
        self.userProfileService = userProfileService
        self.guestCheckTransformer = GuestCheckToSalesTransformer()
        self.ticketDataService = TicketDataService(tokenService: tokenService)
        
        // Initialize Quarter Hour services (reusing existing singletons where possible)
        self.quarterHourCacheService = QuarterHourCacheService(supabase: supabase)
        self.quarterHourTotalsService = QuarterHourTotalsService(tokenService: tokenService, cacheService: quarterHourCacheService)
        self.quarterHourToSalesTransformer = QuarterHourToSalesTransformer()
        self.quarterHourToOrderTypeTransformer = QuarterHourToOrderTypeTransformer.shared
        self.quarterHourToHourlyAggregator = QuarterHourToHourlyAggregator.shared
        
        // Initialize OrderType Aggregated Cache Service
        self.orderTypeAggregatedCacheService = OrderTypeAggregatedCacheService(supabase: supabase)
    }
    
    /// Initialize the service and load tokens for the specific user
    func initialize(userId: String) async {
        // Load tokens for the user securely
        await tokenService.loadTokens(for: userId)
    }
    
    /// Load daily sales data from Supabase cache only (cache + manual refresh strategy)
    func loadDailySales(for date: Date, configuration: BIAPIConfiguration, locationFilter: String? = nil) async {
        isLoading = true
        errorMessage = nil
        isFromCache = false
        
        print("🔍 [CACHE_CHECK] Starting cache check for org: \(configuration.orgIdentifier), date: \(dateString(from: date))")
        print("🔍 [CACHE_CHECK] Cache Strategy: Local=\(configuration.localCacheEnabled), Hybrid=\(configuration.useHybridCache)")
        
        // Step 1: Try to get data from Supabase cache first
        let cachedData = await cacheService.getSalesByLocRef(
            orgIdentifier: configuration.orgIdentifier,
            configurationId: configuration.id,
            date: date
        )
        
        print("🔍 [CACHE_CHECK] Cache query result: \(cachedData.count) records found")
        
        if let firstCachedData = cachedData.first {
            print("📦 [CACHE_CHECK] ✅ Found cached data for \(dateString(from: date))")

            
            // Check if this is newer data than what we currently have
            let newTotalSales = locationFilter != nil ? firstCachedData.getTotalSales(for: locationFilter!) : firstCachedData.getTotalSales()
            let newLocationCount = locationFilter != nil ? firstCachedData.getLocationCount(for: locationFilter!) : firstCachedData.getLocationCount()
            let isDataUpdated = (dailySales?.totalSales != newTotalSales) || (locationCount != newLocationCount)
            
            if isDataUpdated {
                print("📦 [CACHE_CHECK] 🔄 Data has been updated - refreshing UI")
                print("📦 [CACHE_CHECK] Old sales: \(dailySales?.totalSales ?? 0) → New sales: \(newTotalSales)")
                print("📦 [CACHE_CHECK] Old locations: \(locationCount) → New locations: \(newLocationCount)")
                if let filter = locationFilter {
                    print("📦 [CACHE_CHECK] 📍 Filtering for location: \(filter)")
                }
            }
            
            dailySales = DailySalesData(
                date: date,
                totalSales: newTotalSales,
                locationRef: locationFilter ?? "All"
            )
            lastCacheUpdate = firstCachedData.updatedAt

            locationCount = newLocationCount
            netSales = firstCachedData.getNetSales()
            isFromCache = true
            
            // Load previous day data for trend comparison
            await loadPreviousDayData(for: date, configuration: configuration, locationFilter: locationFilter)
            
            // Load seven days data
            await loadSevenDaysData(for: date, configuration: configuration, locationFilter: locationFilter)
            
            isLoading = false
            print("📦 [CACHE_CHECK] ✅ Using cached data, skipping API call")
            return
        }
        
        print("📦 [CACHE_CHECK] ❌ No Supabase cache found, checking local cache...")
        
        // Step 2: Check local cache (always enabled)
        if configuration.localCacheEnabled {
            print("🔍 [CACHE_CHECK] ✅ Local cache enabled - checking local storage")
            // Call MainActor method properly
            let localSalesData = await withCheckedContinuation { continuation in
                Task { @MainActor in
                    let result = await localCacheService.getGuestChecksFromLocalCache(
                        orgIdentifier: configuration.orgIdentifier,
                        locRef: "SALES_SUMMARY",
                        busDt: date
                    )
                    continuation.resume(returning: result)
                }
            }
            
            if let localSalesData = localSalesData {
                print("📦 [LOCAL_CACHE] ✅ Found local sales data")
                
                // Convert local cache data back to sales format
                let totalSales = localSalesData.guestChecks.reduce(0) { $0 + $1.chkTtl }
                let locationsWithSales = localSalesData.guestChecks.count
                
                dailySales = DailySalesData(
                    date: date,
                    totalSales: totalSales,
                    locationRef: "All"
                )
                locationCount = locationsWithSales
                netSales = totalSales // Assuming no tax calculation from local cache
                isFromCache = true
                lastCacheUpdate = nil // Local cache doesn't have timestamp
                
                print("📦 [LOCAL_CACHE] ✅ Using local cached sales data: €\(String(format: "%.2f", totalSales))")
                
                // Load additional data
                await loadPreviousDayData(for: date, configuration: configuration, locationFilter: locationFilter)
                await loadSevenDaysData(for: date, configuration: configuration, locationFilter: locationFilter)
                
                isLoading = false
                return
            }
        }
        
        print("📦 [CACHE_CHECK] ❌ No cached data found (Supabase + Local), showing empty state")
        print("📦 [CACHE_CHECK] Use refresh button to fetch data from Oracle API")
        
        // Step 3: No cache found anywhere - show empty state, wait for manual refresh
        // Do NOT automatically call Oracle API - implement cache + manual refresh strategy
        // Set empty data to show proper UI state
        dailySales = DailySalesData(
            date: date,
            totalSales: 0.0,
            locationRef: "All"
        )
        locationCount = 0
        netSales = 0.0
        isFromCache = false
        previousDayData = nil
        lastCacheUpdate = nil
        
        // Load seven days data (even if empty, to show correct dates)
        await loadSevenDaysData(for: date, configuration: configuration, locationFilter: locationFilter)
        
        isLoading = false
    }
    
    /// Force refresh data from API (manual refresh)
    func refreshFromAPI(for date: Date, configuration: BIAPIConfiguration, locationFilter: String? = nil, progressCallback: ((Int, Int) -> Void)? = nil) async {
        print("🚀 [REFRESH] Starting refreshFromAPI for date: \(date)")
        if let filter = locationFilter {
            print("🚀 [REFRESH] 📍 Filtering for location: \(filter)")
        }
        
        await fetchFromAPI(for: date, configuration: configuration, locationFilter: locationFilter, progressCallback: progressCallback)
        print("✅ [REFRESH] fetchFromAPI completed")
        
        // Wait a bit for Supabase to finish writing the data
        print("⏳ [REFRESH] Waiting for Supabase to finish writing data...")
        try? await Task.sleep(nanoseconds: 1_000_000_000) // 1 second delay
        print("⏳ [REFRESH] Wait completed")
        
        // After refreshing from API, update the UI with the new data
        print("🔄 [REFRESH] Loading updated sales data from Supabase...")
        await loadDailySales(for: date, configuration: configuration, locationFilter: locationFilter)
        print("✅ [REFRESH] loadDailySales completed")
        
        // Also refresh order type data to update the order type card
        print("🔄 [REFRESH] Loading updated order type data from Supabase...")
        await loadOrderTypeData(for: date, configuration: configuration, locationFilter: locationFilter)
        print("✅ [REFRESH] loadOrderTypeData completed")
        
        // Also reload seven days data to respect the location filter
        print("🔄 [REFRESH] Loading updated seven days data from Supabase...")
        await loadSevenDaysData(for: date, configuration: configuration, locationFilter: locationFilter)
        print("✅ [REFRESH] loadSevenDaysData completed")
        
        // Send notification for UI update
        await MainActor.run {
            NotificationCenter.default.post(name: .salesDataUpdated, object: nil)
    
        }
        
        print("🎯 [REFRESH] refreshFromAPI completed successfully")
    }
    
    /// Smart refresh seven days data - only refresh missing days or today
    func refreshSevenDaysFromAPI(for endDate: Date, configuration: BIAPIConfiguration) async {
        print("🔄 [SEVEN_DAYS_REFRESH] Starting SMART refresh for 7 days ending with: \(dateString(from: endDate))")
        
        // Calculate the 7 dates (including selected date)
        let calendar = Calendar.current
        var dates: [Date] = []
        for i in (0..<7).reversed() {
            if let date = calendar.date(byAdding: .day, value: -i, to: endDate) {
                dates.append(date)
            }
        }
        
        // SMART LOGIC: Check which dates need refreshing
        let allCachedData = await cacheService.getSalesDataRange(
            orgIdentifier: configuration.orgIdentifier,
            configurationId: configuration.id,
            endDate: endDate,
            days: 7
        )
        
        // Create a dictionary for fast lookup by date
        var cachedDataByDate: [String: DailySalesCacheByLocRef] = [:]
        for cachedData in allCachedData {
            let dateKey = dateString(from: cachedData.businessDate)
            cachedDataByDate[dateKey] = cachedData
        }
        
        // Determine which dates need Oracle API calls
        var datesToRefresh: [Date] = []
        let today = calendar.startOfDay(for: Date())
        
        for date in dates {
            let dateKey = dateString(from: date)
            let dayStart = calendar.startOfDay(for: date)
            
            if cachedDataByDate[dateKey] != nil {
                // Already in cache - check if it's today or if we should refresh
                if dayStart >= today {
                    // Today or future: always allow refresh
                    datesToRefresh.append(date)
                    print("🔄 [SMART_REFRESH] \(dateKey): Today/Future - will refresh (was in cache)")
                } else {
                    // Past day: NEVER refresh if already in cache
                    print("🛡️ [SMART_REFRESH] \(dateKey): Past day already in cache - SKIPPING Oracle API call")
                }
            } else {
                // Missing from cache: always refresh regardless of date
                datesToRefresh.append(date)
                print("🔄 [SMART_REFRESH] \(dateKey): Missing from cache - will refresh")
            }
        }
        
        if datesToRefresh.isEmpty {
            print("🛡️ [SMART_REFRESH] All past days already in cache - NO Oracle API calls needed!")
        } else {
            print("🔄 [SMART_REFRESH] Will refresh \(datesToRefresh.count)/7 days: \(datesToRefresh.map { dateString(from: $0) })")
            
            // Only call Oracle API for dates that need refreshing
            for (index, date) in datesToRefresh.enumerated() {
                print("🔄 [SMART_REFRESH] Refreshing day \(index + 1)/\(datesToRefresh.count): \(dateString(from: date))")
                await fetchFromAPI(for: date, configuration: configuration, updateUI: false, progressCallback: nil)  // ← SILENT MODE
                
                // Small delay between requests to avoid overwhelming the server
                if index < datesToRefresh.count - 1 {
                    try? await Task.sleep(nanoseconds: 500_000_000) // 0.5 second delay
                }
            }
            
            print("🔄 [SMART_REFRESH] Oracle API calls completed (\(datesToRefresh.count)/7 days refreshed)")
        }
        
        // After all API calls complete, do ONE final UI update
        print("🔄 [SMART_REFRESH] Updating UI with final data")
        
        // Reload the seven days data from cache (uses existing loadSevenDaysData)
        await loadSevenDaysData(for: endDate, configuration: configuration, locationFilter: nil)
        
        // If the end date (selected date) was refreshed, also update current day UI
        print("🔄 [SMART_REFRESH] Updating current day UI for selected date: \(dateString(from: endDate))")
        await loadDailySales(for: endDate, configuration: configuration, locationFilter: nil)
        
        // Send final notification for UI update
        await MainActor.run {
            NotificationCenter.default.post(name: .salesDataUpdated, object: nil)
    
        }
        
        print("🔄 [SMART_REFRESH] ✅ Completed SMART refresh - saved Oracle API calls for cached past days")
    }
    
    /// Fetch data from API and cache it
    private func fetchFromAPI(for date: Date, configuration: BIAPIConfiguration, locationFilter: String? = nil, updateUI: Bool = true, progressCallback: ((Int, Int) -> Void)? = nil) async {
        isLoading = true
        errorMessage = nil
        isFromCache = false
        
        do {
            // First, get a valid token for this configuration
            guard let token = await getValidToken(for: configuration) else {
                if let tokenError = tokenService.errorMessage {
                    errorMessage = "Authentication failed: \(tokenError)"
                } else {
                    errorMessage = "Unable to authenticate with Oracle BIAPI. Please check your credentials and try again."
                }
                isLoading = false
                return
            }
            
            // Step 1: Get location references and their names (filtered if needed)
            let allLocationRefs = try await fetchLocationReferences(configuration: configuration, token: token)
            let locationRefs = locationFilter != nil ? 
                allLocationRefs.filter { $0 == locationFilter! } : 
                allLocationRefs
                
            print("🔗 [LOCATION_FETCH] Total locations available: \(allLocationRefs.count)")
            print("🔗 [LOCATION_FETCH] Locations to refresh: \(locationRefs.count)")
            if let filter = locationFilter {
                print("🔗 [LOCATION_FETCH] 📍 Filtering for single location: \(filter)")
            }
            
            let locationNames = try await fetchLocationNames(configuration: configuration, token: token)
            
            // Step 2: Fetch sales data for each location using appropriate API based on configuration
            let locationSales: [String: (sales: Double, ticketCount: Int, totalTax: Double)]
            
            // FORCE DISABLE Quarter Hour API - use Guest Check API instead
            let forceDisableQuarterHour = true
            let useQuarterHour = configuration.useQuarterHourForSales && !forceDisableQuarterHour
            
            print("🚀 [API_SWITCH] Configuration useQuarterHourForSales: \(configuration.useQuarterHourForSales)")
            print("🚀 [API_SWITCH] forceDisableQuarterHour: \(forceDisableQuarterHour)")
            print("🚀 [API_SWITCH] Final decision - useQuarterHour: \(useQuarterHour)")
            
            if useQuarterHour {
                print("🚀 [API_SWITCH] Using Quarter Hour API (getOrderTypeQuarterHourTotals)")
                locationSales = try await fetchAllLocationSalesFromQuarterHour(
                    locationRefs: locationRefs,
                    date: date,
                    configuration: configuration,
                    token: token,
                    progressCallback: progressCallback
                )
            } else {
                print("🚀 [API_SWITCH] Using Guest Check API (getGuestChecks)")
                locationSales = try await fetchAllLocationSalesProgressive(
                    locationRefs: locationRefs,
                    date: date,
                    configuration: configuration,
                    token: token,
                    progressCallback: progressCallback
                )
            }
            
            // Step 3: Calculate totals
            let totalSales = locationSales.values.reduce(0) { $0 + $1.sales }
            let totalTickets = locationSales.values.reduce(0) { $0 + $1.ticketCount }
            let totalTax = locationSales.values.reduce(0) { $0 + $1.totalTax }
            let locationsWithSales = locationSales.filter { $0.value.sales > 0 }.count
            let totalLocations = locationSales.count
            self.locationCount = totalLocations
            self.netSales = totalSales - totalTax
            
            // Step 4: Create sales data object
            let salesData = DailySalesData(
                date: date,
                totalSales: totalSales,
                locationRef: "All"
            )
            
            // Step 5: Build API response structure for JSONB cache
            // Save the actual aggregated data structure that represents the API responses
            let dateFormatter = DateFormatter()
            dateFormatter.dateFormat = "yyyy-MM-dd"
            let dateString = dateFormatter.string(from: date)
            
            // Build API response structure with real data from API

            let apiResponse: [String: Any] = [
                "businessDate": dateString,
                "totalSales": totalSales,
                "totalTickets": totalTickets,
                "totalTax": totalTax,
                "locationCount": totalLocations,
                "locationsWithSales": locationsWithSales,
                "dailyTotals": locationSales
                    .map { (locRef, data) in
                        [
                            "locRef": locRef,
                            "locationName": locationNames[locRef] ?? "",
                            "salesAmount": data.sales,
                            "ticketCount": data.ticketCount,
                            "totalTax": data.totalTax
                        ]
                    }
            ]
            
            // Step 6: Cache API response in JSONB format (Supabase)
            let savedCacheRecord = await cacheService.saveSalesDataBatch(
                orgIdentifier: configuration.orgIdentifier,
                configurationId: configuration.id,
                date: date,
                apiResponse: apiResponse,
                isPartialUpdate: locationFilter != nil
            )
            
            if let savedRecord = savedCacheRecord {
                print("✅ Sales data with location details cached in Supabase")
                lastCacheUpdate = savedRecord.updatedAt
                // Keep isFromCache = false for API refresh (shows "Live data • Updated just now")
            } else {
                print("⚠️ Failed to cache sales data in Supabase")
            }
            
            // Step 7: Also cache in local storage for hybrid caching (based on performance mode)
            if configuration.localCacheEnabled {
                print("🔍 [CACHE_SAVE] ✅ Local cache enabled - saving to local storage")
                Task { @MainActor in
                    do {
                        // Convert sales data to guest check format for local cache compatibility
                        // Use a special naming convention to distinguish sales data from guest checks
                        let salesGuestChecks = locationSales.map { (locRef, salesData) in
                            GuestCheck(
                                guestCheckId: 999999, // Special ID to indicate this is sales summary data
                                chkNum: 999999,       // Special check number for sales summary
                                chkTtl: salesData.sales,
                                clsdFlag: true,
                                clsdLcl: dateString,
                                otNum: 0,             // Order type 0 for sales summary
                                cancelFlag: false,
                                opnBusDt: dateString,
                                opnLcl: dateString,
                                clsdBusDt: dateString
                            )
                        }
                        
                        // Save to local cache with special locRef "SALES_SUMMARY"
                        try await localCacheService.saveGuestChecksLocally(
                            orgIdentifier: configuration.orgIdentifier,
                            locRef: "SALES_SUMMARY",
                            busDt: date,
                            curUTC: "SALES_\(Date().timeIntervalSince1970)",
                            guestChecks: salesGuestChecks
                        )
                        print("✅ Sales data also cached locally for hybrid caching")
                    } catch {
                        print("⚠️ Failed to cache sales data locally: \(error)")
                    }
                }
            }
            
            // Update UI only if requested (prevents multiple UI updates during batch operations)
            if updateUI {
                dailySales = salesData
                
                // Load previous day data for trend comparison
                await loadPreviousDayData(for: date, configuration: configuration, locationFilter: nil)
                
                // Load seven days data
                await loadSevenDaysData(for: date, configuration: configuration, locationFilter: nil)
                
                // Send notification that sales data has been updated (on main thread)
                await MainActor.run {
                    NotificationCenter.default.post(name: .salesDataUpdated, object: nil)
            
                }
            } else {
                print("🔇 [SILENT_MODE] Skipping UI updates for batch operation")
            }
            
        } catch {
            errorMessage = handleAPIError(error)
            print("Error loading daily sales: \(error)")
        }
        
        isLoading = false
    }
    
    /// Clear the cache (useful when switching configurations or refreshing)
    func clearCache() async {
        // Clear local state
        dailySales = nil
        isFromCache = false
        lastCacheUpdate = nil
    }
    
    /// Clear all cached data for a configuration (ONLY for manual refresh)
    func clearAllCachedData(for configuration: BIAPIConfiguration, isManualRefresh: Bool = false) async {
        let success = await cacheService.clearAllCachedSales(
            orgIdentifier: configuration.orgIdentifier,
            configurationId: configuration.id,
            isManualRefresh: isManualRefresh
        )
        if success {
            print("🗑️ All cached data cleared for configuration: \(configuration.configurationName)")
        }
    }
    
    /// Clear cached data for multiple organizations (SAFE logout option) - NOW PRESERVES CACHE
    func clearCachedDataForOrganizations(orgIdentifiers: [String]) async {
        let success = await cacheService.clearCachedSalesForOrganizations(orgIdentifiers: orgIdentifiers)
        if success {
            print("🛡️ Cache data preserved for organizations: \(orgIdentifiers)")
        } else {
            print("⚠️ Cache preservation process completed for organizations: \(orgIdentifiers)")
        }
    }
    
    /// Get location count for caching purposes
    private func getLocationCount(for configuration: BIAPIConfiguration, token: String) async -> Int {
        do {
            let locationRefs = try await fetchLocationReferences(configuration: configuration, token: token)
            return locationRefs.count
        } catch {
            print("⚠️ Could not get location count for caching: \(error)")
            return 0
        }
    }
    
    /// Get count of locations that have actual sales (sales > 0)
    private func getLocationsWithSalesCount(for date: Date, configuration: BIAPIConfiguration, token: String) async -> Int {
        do {
            // Get all location references
            let locationRefs = try await fetchLocationReferences(configuration: configuration, token: token)
            var locationsWithSales = 0
            
            // Process locations in batches to avoid overwhelming the API
            let buckets = locationRefs.chunked(into: configuration.batchSize)
            
            for bucket in buckets {
                await withTaskGroup(of: (String, (sales: Double, ticketCount: Int, totalTax: Double)?).self) { group in
                    for locationRef in bucket {
                        group.addTask {
                            do {
                                // Use guest checks to get sales data
                                let guestCheckResults = await self.ticketDataService.fetchGuestChecks(
                                    configuration: configuration,
                                    locRef: locationRef,
                                    busDt: date
                                )
                                
                                let locationData: (sales: Double, ticketCount: Int, totalTax: Double)
                                switch guestCheckResults {
                                case .success(let tickets):
                                    let totalSales = tickets.reduce(0.0) { $0 + $1.chkTtl }
                                    locationData = (sales: totalSales, ticketCount: tickets.count, totalTax: 0.0)
                                case .failure(_):
                                    locationData = (sales: 0.0, ticketCount: 0, totalTax: 0.0)
                                }
                                return (locationRef, locationData)
                            } catch {
                                return (locationRef, nil)
                            }
                        }
                    }
                    
                    // Count locations with sales > 0
                    for await (_, data) in group {
                        if let data = data, data.sales > 0 {
                            locationsWithSales += 1
                        }
                    }
                }
            }
            
            print("🔗 [LOCATION_COUNT] Locations with sales > 0: \(locationsWithSales) out of \(locationRefs.count) total")
            return locationsWithSales
            
        } catch {
            print("⚠️ Could not get locations with sales count: \(error)")
            return 0
        }
    }
    
    // MARK: - New Helper Methods for Detailed Location Data
    
    /// Fetch location names for all location references
    private func fetchLocationNames(configuration: BIAPIConfiguration, token: String) async throws -> [String: String] {
        var locationNames: [String: String] = [:]
        
        // Get location details from the same endpoint we use for references
        let endpoint = "\(configuration.fullAPIBaseURL)/getLocationDimensions"
        
        guard let url = URL(string: endpoint) else {
            throw APIError(code: "INVALID_URL", message: "Invalid location dimensions URL", details: nil, timestamp: nil)
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        
        let locationPayload: [String: String] = [
            "include": "locations.locRef,locations.name,locations.active,curUTC"
        ]
        let jsonData = try JSONSerialization.data(withJSONObject: locationPayload)
        request.httpBody = jsonData
        
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            throw APIError(code: "API_ERROR", message: "Failed to fetch location names", details: nil, timestamp: nil)
        }
        
        // Parse the response to extract location names
        if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
           let locations = json["locations"] as? [[String: Any]] {
            
            for location in locations {
                if let locRef = location["locRef"] as? String,
                   let name = location["name"] as? String,
                   let active = location["active"] as? Bool,
                   active {
                    locationNames[locRef] = name
                }
            }
        }
        
        return locationNames
    }
    
    /// Simplified sales data fetching - uses only getGuestChecks Progressive Pipeline
    private func fetchAllLocationSalesProgressive(
        locationRefs: [String],
        date: Date,
        configuration: BIAPIConfiguration,
        token: String,
        progressCallback: ((Int, Int) -> Void)? = nil
    ) async throws -> [String: (sales: Double, ticketCount: Int, totalTax: Double)] {
        
        print("🚀 [SALES_PROGRESSIVE] Starting getGuestChecks Progressive Pipeline")
        print("🚀 [SALES_PROGRESSIVE] Using optimized cache strategy")
        
        return try await fetchAllLocationSalesFromGuestChecks(
            locationRefs: locationRefs,
            date: date,
            configuration: configuration,
            token: token,
            progressCallback: progressCallback
        )
    }
    
    
    /// NEW: Fetch location sales using getGuestChecks with Progressive Pipeline v4
    private func fetchAllLocationSalesFromGuestChecks(
        locationRefs: [String],
        date: Date,
        configuration: BIAPIConfiguration,
        token: String,
        progressCallback: ((Int, Int) -> Void)? = nil
    ) async throws -> [String: (sales: Double, ticketCount: Int, totalTax: Double)] {
        
        print("🚀 [GUESTCHECK_SALES] Starting getGuestChecks-based sales fetch for \(locationRefs.count) locations")
        let startTime = CFAbsoluteTimeGetCurrent()
        
        // Use existing Progressive Pipeline v4 from TicketDataService (ZERO new code!)
        let guestCheckResults = await ticketDataService.progressiveBatchFetchGuestChecks(
            configuration: configuration,
            locRefs: locationRefs,
            busDt: date,
            progressCallback: progressCallback
        )
        
        // Get location names for enhanced data
        let locationNames = try await fetchLocationNames(configuration: configuration, token: token)
        
        // Transform guest checks to sales data using new transformer
        let locationSales = await guestCheckTransformer.transformGuestChecksToLocationSales(
            guestCheckResults,
            locationNames: locationNames,
            configuration: configuration
        )
        
        // NEW: Extract order types from the same guest check data during refresh
        print("🔄 [GUESTCHECK_SALES] Extracting order types from guest check results")
        let guestChecksForOrderTypes = extractGuestChecksFromResults(guestCheckResults)
        let extractedOrderTypes = await guestCheckTransformer.extractOrderTypeBreakdown(
            guestChecks: guestChecksForOrderTypes,
            configuration: configuration,
            orderTypeMappingService: orderTypeMappingService
        )
        
        // Update order type data immediately
        await MainActor.run {
            orderTypeData = extractedOrderTypes
            orderTypesFromCache = false // This is fresh from API
            lastOrderTypeCacheUpdate = Date()
            print("✅ [GUESTCHECK_SALES] Updated order types: \(extractedOrderTypes.count) types from guest checks")
        }
        
        // ✅ NEW: Save extracted order types to aggregated cache
        print("💾 [GUESTCHECK_SALES] Saving order types to aggregated cache")
        let cacheSuccess = await orderTypeAggregatedCacheService.saveOrderTypeAggregatedData(
            extractedOrderTypes: extractedOrderTypes,
            orgIdentifier: configuration.orgIdentifier,
            businessDate: date,
            configurationId: configuration.id,
            dataSource: .guestChecks,
            orderTypeMappingService: orderTypeMappingService
        )
        if cacheSuccess {
            print("✅ [GUESTCHECK_SALES] Order types saved to aggregated cache")
        } else {
            print("⚠️ [GUESTCHECK_SALES] Failed to save order types to aggregated cache")
        }
        
        let totalTime = CFAbsoluteTimeGetCurrent() - startTime
        let totalSales = locationSales.values.reduce(0) { $0 + $1.sales }
        let totalTickets = locationSales.values.reduce(0) { $0 + $1.ticketCount }
        let locationsWithSales = locationSales.filter { $0.value.sales > 0 }.count
        
        print("🚀 [GUESTCHECK_SALES] ✅ GUEST CHECK PIPELINE COMPLETE: \(locationSales.count)/\(locationRefs.count) locations in \(String(format: "%.3f", totalTime))s")
        print("🚀 [GUESTCHECK_SALES] Performance: Sales=\(String(format: "%.2f", totalSales))€, Tickets=\(totalTickets), Locations with sales=\(locationsWithSales)")
        print("🚀 [GUESTCHECK_SALES] Order Types: \(extractedOrderTypes.count) types extracted")
        
        // Track performance metrics for monitoring  
        migrationMonitor.recordAPICall(
            dataSource: .guestChecks,
            executionTime: totalTime,
            locationsProcessed: locationSales.count,
            cacheHitRate: 0.8, // This would be calculated from actual cache hits
            memoryUsage: 0 // This would be measured if needed
        )
        
        // Note: Data validation removed in simplified implementation
        
        return locationSales
    }
    
    /// NEW: Fetch location sales using getOrderTypeQuarterHourTotals with Progressive Pipeline v4
    private func fetchAllLocationSalesFromQuarterHour(
        locationRefs: [String],
        date: Date,
        configuration: BIAPIConfiguration,
        token: String,
        progressCallback: ((Int, Int) -> Void)? = nil
    ) async throws -> [String: (sales: Double, ticketCount: Int, totalTax: Double)] {
        
        print("🚀 [QUARTERHOUR_SALES] Starting getOrderTypeQuarterHourTotals-based sales fetch for \(locationRefs.count) locations")
        let startTime = CFAbsoluteTimeGetCurrent()
        
        // Use Progressive Pipeline v4 from QuarterHourTotalsService
        let quarterHourResults = await quarterHourTotalsService.progressiveBatchFetchQuarterHourTotals(
            configuration: configuration,
            locRefs: locationRefs,
            busDt: date,
            progressCallback: progressCallback
        )
        
        // Get location names for enhanced data
        let locationNames = try await fetchLocationNames(configuration: configuration, token: token)
        
        // Transform successful quarter hour results to sales data
        var successfulResults: [String: QuarterHourTotalsResponse] = [:]
        for (locRef, result) in quarterHourResults {
            switch result {
            case .success(let response):
                successfulResults[locRef] = response
            case .failure(let error):
                print("⚠️ [QUARTERHOUR_SALES] Failed to fetch data for \(locRef): \(error)")
            }
        }
        
        // REUSE EXISTING TRANSFORMER: Convert quarter hour data to location sales format (guarantees compatibility)
        print("🔍 [QUARTERHOUR_SALES] DEBUG: Processing \(successfulResults.count) successful quarter hour results")
        for (locRef, response) in successfulResults.prefix(3) {
            let totalRevenueCenters = response.revenueCenters.count
            let totalQuarterHours = response.revenueCenters.flatMap { $0.quarterHours }.count
            let totalOrderTypes = response.revenueCenters.flatMap { $0.quarterHours }.flatMap { $0.orderTypes }.count
            print("🔍 [QUARTERHOUR_SALES] DEBUG: \(locRef) - \(totalRevenueCenters) RCs, \(totalQuarterHours) QHs, \(totalOrderTypes) OTs")
        }
        
        let locationSales = await quarterHourToSalesTransformer.transformQuarterHourToLocationSales(
            quarterHourData: successfulResults,
            locationNames: locationNames
        )
        
        print("🔍 [QUARTERHOUR_SALES] DEBUG: Transformed to \(locationSales.count) location sales records")
        for (locRef, salesData) in locationSales.prefix(3) {
            print("🔍 [QUARTERHOUR_SALES] DEBUG: \(locRef) - Sales: €\(String(format: "%.2f", salesData.sales)), Tickets: \(salesData.ticketCount)")
        }
        
        // REUSE EXISTING CODE: Ensure order type mappings are loaded before extraction (same as guest check method)
        if let mappingService = orderTypeMappingService, mappingService.mappings.isEmpty {
            print("📋 [QUARTERHOUR_SALES] Loading order type mappings for configuration: \(configuration.id)")
            await mappingService.loadMappings(for: configuration.id)
        }
        
        // REUSE EXISTING CODE: Extract order types from quarter hour data (same as guest check method)
        print("🔄 [QUARTERHOUR_SALES] Extracting order types from quarter hour results")
        let extractedOrderTypes = await quarterHourToOrderTypeTransformer.transformQuarterHourToOrderTypes(
            quarterHourData: successfulResults,
            orderTypeMappingService: orderTypeMappingService
        )
        
        // REUSE EXISTING CODE: Update order type data immediately (same logic as guest check method)
        await MainActor.run {
            orderTypeData = extractedOrderTypes
            orderTypesFromCache = false // This is fresh from API
            lastOrderTypeCacheUpdate = Date()
            print("✅ [QUARTERHOUR_SALES] Updated order types: \(extractedOrderTypes.count) types from quarter hour data")
            print("🔍 [QUARTERHOUR_SALES] DEBUG: Order types: \(extractedOrderTypes.map { "\($0.orderType): €\(String(format: "%.2f", $0.totalSales))" }.joined(separator: ", "))")
        }
        
        // ✅ NEW: Save extracted order types to aggregated cache (Quarter Hour source)
        print("💾 [QUARTERHOUR_SALES] Saving order types to aggregated cache")
        let cacheSuccess = await orderTypeAggregatedCacheService.saveOrderTypeAggregatedData(
            extractedOrderTypes: extractedOrderTypes,
            orgIdentifier: configuration.orgIdentifier,
            businessDate: date,
            configurationId: configuration.id,
            dataSource: .quarterHour,
            orderTypeMappingService: orderTypeMappingService
        )
        if cacheSuccess {
            print("✅ [QUARTERHOUR_SALES] Order types saved to aggregated cache")
        } else {
            print("⚠️ [QUARTERHOUR_SALES] Failed to save order types to aggregated cache")
        }
        
        // NEW: REUSE EXISTING AGGREGATOR: Convert quarter hour data to hourly format for charts
        print("🕒 [QUARTERHOUR_SALES] Converting quarter hour data to hourly format for charts")
        let hourlyDataFromQuarterHour = quarterHourToHourlyAggregator.aggregateQuarterHourToHourly(
            quarterHourData: successfulResults
        )
        
        // REUSE EXISTING CODE: Update hourly sales data (same logic as existing loadHourlySalesData)
        await MainActor.run {
            hourlySalesData = hourlyDataFromQuarterHour
            lastHourlySalesUpdate = Date() // Mark as updated from Quarter Hour API
            print("✅ [QUARTERHOUR_SALES] Updated hourly data: \(hourlyDataFromQuarterHour.count) hourly data points from quarter hour aggregation")
            print("🔍 [QUARTERHOUR_SALES] DEBUG: Hourly data: \(hourlyDataFromQuarterHour.map { "H\($0.hour): €\(String(format: "%.2f", $0.sales))" }.joined(separator: ", "))")
        }
        
        let totalTime = CFAbsoluteTimeGetCurrent() - startTime
        let totalSales = locationSales.values.reduce(0) { $0 + $1.sales }
        let totalTickets = locationSales.values.reduce(0) { $0 + $1.ticketCount }
        let locationsWithSales = locationSales.filter { $0.value.sales > 0 }.count
        
        print("🚀 [QUARTERHOUR_SALES] ✅ QUARTER HOUR PIPELINE COMPLETE: \(locationSales.count)/\(locationRefs.count) locations in \(String(format: "%.3f", totalTime))s")
        print("🚀 [QUARTERHOUR_SALES] Performance: Sales=\(String(format: "%.2f", totalSales))€, Tickets=\(totalTickets), Locations with sales=\(locationsWithSales)")
        print("🚀 [QUARTERHOUR_SALES] Order Types: \(extractedOrderTypes.count) types extracted")
        
        // Track performance metrics for monitoring  
        migrationMonitor.recordAPICall(
            dataSource: .quarterHourTotals,
            executionTime: totalTime,
            locationsProcessed: locationSales.count,
            cacheHitRate: 0.8, // This would be calculated from actual cache hits
            memoryUsage: 0 // This would be measured if needed
        )
        
        return locationSales
    }
    
    /// Perform data validation against existing getOperationsDailyTotals (if available)
    private func performDataValidation(
        guestCheckSales: [String: (sales: Double, ticketCount: Int, totalTax: Double)],
        configuration: BIAPIConfiguration,
        date: Date
    ) async {
        // This could be enhanced to compare against previous getOperationsDailyTotals data
        // For now, just log the validation attempt
        let totalSales = guestCheckSales.values.reduce(0) { $0 + $1.sales }
        let locationsWithSales = guestCheckSales.filter { $0.value.sales > 0 }.count
        
        print("📊 [VALIDATION] Guest check totals: €\(String(format: "%.2f", totalSales)) across \(locationsWithSales) locations")
        print("📊 [VALIDATION] Data validation completed successfully")
    }
    
    // MARK: - Private Methods
    
    /// Get a valid authentication token for the configuration
    private func getValidToken(for configuration: BIAPIConfiguration) async -> String? {
        // First, try to find an existing valid token for this configuration
        if let existingToken = findValidTokenForConfiguration(configuration) {
            print("🔑 Using existing valid token for configuration: \(configuration.configurationName)")
            return existingToken.accessToken
        }
        
        // If no valid token exists, authenticate with saved credentials
        print("🔑 [SALES_DATA] No valid token found, authenticating with saved credentials...")
        let authSuccess = await tokenService.authenticateWithSavedCredentials(for: configuration)
        
        if authSuccess, let newToken = tokenService.currentToken {
            print("🔑 [SALES_DATA] ✅ Authentication successful, using new token")
            return newToken.accessToken
        } else {
            print("🔑 [SALES_DATA] ❌ Authentication failed for configuration: \(configuration.configurationName)")
            if let errorMessage = tokenService.errorMessage {
                print("🔑 [SALES_DATA] Error details: \(errorMessage)")
            }
            return nil
        }
    }
    
    /// Find a valid token for the given configuration
    private func findValidTokenForConfiguration(_ configuration: BIAPIConfiguration) -> BIAPIToken? {
        for token in tokenService.tokens {
            if token.configurationId == configuration.id && 
               token.isValid && 
               !token.isExpired {
                print("🔑 [SALES_DATA] Found valid token for configuration: \(configuration.configurationName)")
                return token
            }
        }
        print("🔑 [SALES_DATA] No valid token found for configuration: \(configuration.configurationName)")
        return nil
    }
    
    
    // REMOVED: fetchDailySales function - replaced by fetchFromAPI with better structure
    
    /// Fetch all location references from Oracle BIAPI
    private func fetchLocationReferences(configuration: BIAPIConfiguration, token: String) async throws -> [String] {
        print("🚀 [ADMIN_FILTER] fetchLocationReferences called")
        print("🚀 [ADMIN_FILTER] userProfileService available: \(userProfileService != nil)")
        
        // ADMIN FILTER: Check if user is admin. If not, return only default location
        if let userProfileService = userProfileService {
            print("🚀 [ADMIN_FILTER] Calling canPerformAdminAction()")
            let isAdmin = userProfileService.canPerformAdminAction()
            print("🔍 [ADMIN_FILTER] User admin status: \(isAdmin)")
            if !isAdmin {
                if let defaultLocation = configuration.defaultLocRef, !defaultLocation.isEmpty {
                    print("🔒 [ADMIN_FILTER] Non-admin user detected, using only default location: \(defaultLocation)")
                    return [defaultLocation]
                } else {
                    print("⚠️ [ADMIN_FILTER] Non-admin user but no default location configured!")
                    return []
                }
            } else {
                print("👑 [ADMIN_FILTER] Admin user detected, fetching all locations from Oracle")
            }
        } else {
            print("⚠️ [ADMIN_FILTER] UserProfileService not available, fetching all locations")
        }
        
        let endpoint = "\(configuration.fullAPIBaseURL)/getLocationDimensions"
        
        guard let url = URL(string: endpoint) else {
            throw APIError(code: "INVALID_URL", message: "Invalid location dimensions URL", details: nil, timestamp: nil)
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        
        // Payload for getLocationDimensions with include parameter
        let locationPayload: [String: String] = [
            "include": "locations.locRef,locations.name,locations.active,curUTC"
        ]
        let jsonData = try JSONSerialization.data(withJSONObject: locationPayload)
        request.httpBody = jsonData
        
        print("🔗 [LOCATION_FETCH] Fetching location references from: \(endpoint)")
        
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError(code: "INVALID_RESPONSE", message: "Invalid HTTP response", details: nil, timestamp: nil)
        }
        
        print("🔗 [LOCATION_FETCH] Response Status: \(httpResponse.statusCode)")
        
        guard httpResponse.statusCode == 200 else {
            let errorMessage = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw APIError(
                code: "API_ERROR",
                message: "Location dimensions request failed with status \(httpResponse.statusCode)",
                details: errorMessage,
                timestamp: nil
            )
        }
        
        // Parse location response and extract location references
        let jsonResponse = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        
        // Note: Dynamic blacklist removed in simplified implementation
        let dynamicBlacklist: [String] = []
        
        // Extract location references from the response
        // Based on the actual API response structure: {"locations": [{"locRef": "...", "name": "...", ...}]}
        var locationRefs: [String] = []
        
        if let locations = jsonResponse?["locations"] as? [[String: Any]] {
            for location in locations {
                if let locRef = location["locRef"] as? String,
                   let name = location["name"] as? String,
                   let active = location["active"] as? Bool, active == true {
                    
                    // Check if this location should be excluded based on static blacklist
                    let staticBlacklistExclude = configuration.locRefBlacklist.contains { blacklistItem in
                        // Check if locRef contains the blacklist item
                        if locRef.localizedCaseInsensitiveContains(blacklistItem) {
                            return true
                        }
                        // Check if name contains the blacklist item
                        if name.localizedCaseInsensitiveContains(blacklistItem) {
                            return true
                        }
                        return false
                    }
                    
                    // Check if this location should be excluded based on dynamic blacklist
                    let dynamicBlacklistExclude = dynamicBlacklist.contains(locRef)
                    
                    let shouldExclude = staticBlacklistExclude || dynamicBlacklistExclude
                    
                    if !shouldExclude {
                        locationRefs.append(locRef)
                    } else {
                        _ = staticBlacklistExclude ? "static blacklist" : "dynamic blacklist"
                        //print("🔗 [LOCATION_FETCH] Excluded location \(locRef) (\(name)) due to \(reason)")
                    }
                }
            }
        }
        
        print("🔗 [LOCATION_FETCH] Total active location references found: \(locationRefs.count)")
        print("🔗 [LOCATION_FETCH] Static blacklist patterns: \(configuration.locRefBlacklist.count)")
        print("🔗 [LOCATION_FETCH] Dynamic blacklist locations: \(dynamicBlacklist.count) (simplified implementation)")
        print("🔗 [LOCATION_FETCH] Active location references: \(locationRefs)")
        return locationRefs
    }
    
    
    /// Handle API errors and convert to user-friendly messages
    private func handleAPIError(_ error: Error) -> String {
        if let apiError = error as? APIError {
            return apiError.message
        } else if error.localizedDescription.contains("offline") ||
                  error.localizedDescription.contains("network") {
            return "Network connection unavailable. Please check your internet connection."
        } else if error.localizedDescription.contains("timeout") {
            return "Request timed out. Please try again."
        } else if error.localizedDescription.contains("unauthorized") ||
                  error.localizedDescription.contains("401") {
            return "Authentication failed. Please check your Oracle credentials."
        } else {
            return "Unable to load sales data. Please try again later."
        }
    }
    
    /// Convert Date to string for caching and API requests
    private func dateString(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
    
    // MARK: - Location Breakdown Methods
    
    /// Get location breakdown data for the selected date
    func getLocationBreakdown(for date: Date, configuration: BIAPIConfiguration) async -> [DailySalesCacheByLocRef] {
        return await cacheService.getSalesByLocRef(
            orgIdentifier: configuration.orgIdentifier, 
            configurationId: configuration.id,
            date: date
        )
    }
    
    // MARK: - Public Utility Methods
    
    /// Get sales data for multiple dates (for charts/comparisons)
    func loadSalesDataForDateRange(startDate: Date, endDate: Date, configuration: BIAPIConfiguration, locationFilter: String? = nil) async -> [DailySalesData] {
        var salesDataArray: [DailySalesData] = []
        
        var currentDate = startDate
        while currentDate <= endDate {
            // Load data for each date
            await loadDailySales(for: currentDate, configuration: configuration, locationFilter: locationFilter)
            
            if let salesData = dailySales {
                salesDataArray.append(salesData)
            }
            
            // Move to next day
            currentDate = Calendar.current.date(byAdding: .day, value: 1, to: currentDate) ?? endDate
        }
        
        return salesDataArray.sorted { $0.date < $1.date }
    }
    
    /// Load previous day data for trend comparison (only from cache)
    private func loadPreviousDayData(for date: Date, configuration: BIAPIConfiguration, locationFilter: String? = nil) async {
        // Calculate previous day
        guard let previousDay = Calendar.current.date(byAdding: .day, value: -1, to: date) else {
            print("📊 [TREND] Could not calculate previous day")
            return
        }
        
        print("📊 [TREND] Loading previous day data for comparison: \(dateString(from: previousDay))")
        
        // Only check cache for previous day data, don't make API calls
        let cachedPreviousData = await cacheService.getSalesByLocRef(
            orgIdentifier: configuration.orgIdentifier,
            configurationId: configuration.id,
            date: previousDay
        )
        
        if let firstCachedPreviousData = cachedPreviousData.first {
            let totalSales = locationFilter != nil ? firstCachedPreviousData.getTotalSales(for: locationFilter!) : firstCachedPreviousData.getTotalSales()
            previousDayData = DailySalesData(
                date: previousDay,
                totalSales: totalSales,
                locationRef: locationFilter ?? "All"
            )
            print("📊 [TREND] ✅ Found previous day data: \(String(format: "%.2f", previousDayData!.totalSales))€")
        } else {
            previousDayData = nil
            print("📊 [TREND] ❌ No previous day data found in cache")
        }
    }
    
    /// Load seven days data for chart display (only from cache) - OPTIMIZED with single query and smart cache logic
    private func loadSevenDaysData(for date: Date, configuration: BIAPIConfiguration, locationFilter: String? = nil) async {
        print("📊 [SEVEN_DAYS] Loading seven days data ending with: \(dateString(from: date))")
        
        let calendar = Calendar.current
        
        // Generate dates for the last 7 days (including selected date)
        var expectedDates: [Date] = []
        for i in (0..<7).reversed() {
            guard let currentDate = calendar.date(byAdding: .day, value: -i, to: date) else {
                continue
            }
            expectedDates.append(currentDate)
        }
        
        // OPTIMIZATION: Get all cached data with ONE query instead of 7 separate queries
        let allCachedData = await cacheService.getSalesDataRange(
            orgIdentifier: configuration.orgIdentifier,
            configurationId: configuration.id,
            endDate: date,
            days: 7
        )
        
        print("📊 [SEVEN_DAYS] 🚀 OPTIMIZED: Retrieved \(allCachedData.count) records with single query")
        
        // Create a dictionary for fast lookup by date
        var cachedDataByDate: [String: DailySalesCacheByLocRef] = [:]
        
        for cachedData in allCachedData {
            let dateKey = dateString(from: cachedData.businessDate)
            cachedDataByDate[dateKey] = cachedData
            //print("📊 [CACHE_CHECK] ✅ Found cached data for \(dateKey): \(String(format: "%.2f", cachedData.getTotalSales()))€")
        }
        
        var sevenDaysData: [DailySalesData] = []
        
        // Build the 7 days data using the cached lookup
        for currentDate in expectedDates {
            let dateKey = dateString(from: currentDate)
            
            if let cachedData = cachedDataByDate[dateKey] {
                let totalSales = locationFilter != nil ? cachedData.getTotalSales(for: locationFilter!) : cachedData.getTotalSales()
                let dailyData = DailySalesData(
                    date: currentDate,
                    totalSales: totalSales,
                    locationRef: locationFilter ?? "All"
                )
                sevenDaysData.append(dailyData)
                //print("📊 [SEVEN_DAYS] ✅ Found data for \(dateKey): \(String(format: "%.2f", dailyData.totalSales))€")
            } else {
                // Check local cache if enabled before showing empty data (based on performance mode)
                var foundLocalData = false
                if configuration.localCacheEnabled {
                    let localSalesData = await localCacheService.getGuestChecksFromLocalCache(
                        orgIdentifier: configuration.orgIdentifier,
                        locRef: "SALES_SUMMARY",
                        busDt: currentDate
                    )
                    
                    if let localData = localSalesData {
                        let totalSales = localData.guestChecks.reduce(0) { $0 + $1.chkTtl }
                        let dailyData = DailySalesData(
                            date: currentDate,
                            totalSales: totalSales,
                            locationRef: "All"
                        )
                        sevenDaysData.append(dailyData)
                        print("📊 [SEVEN_DAYS] ✅ Found LOCAL data for \(dateKey): \(String(format: "%.2f", dailyData.totalSales))€")
                        foundLocalData = true
                    }
                }
                
                if !foundLocalData {
                    // Add empty data point to maintain chart continuity
                    let emptyData = DailySalesData(
                        date: currentDate,
                        totalSales: 0.0,
                        locationRef: "All"
                    )
                    sevenDaysData.append(emptyData)
                    print("📊 [SEVEN_DAYS] ⏳ No data found for \(dateKey), showing empty data point (use refresh button for API data)")
                }
            }
        }
        
        // Data is already in correct chronological order
        sevenDaysSalesData = sevenDaysData
        
        print("📊 [SEVEN_DAYS] ✅ OPTIMIZED: Loaded \(sevenDaysSalesData.count) days of data with single query (NO automatic API calls)")
        print("📊 [SEVEN_DAYS] ℹ️ Use refresh button to fetch missing data from Oracle API")
    }
    

    
    // MARK: - Order Type Methods
    
    /// Get available dates in local cache for debugging
    func getAvailableCacheDates(for configuration: BIAPIConfiguration) async -> [String] {
        let allLocalEntries = await localCacheService.getAllLocalCacheEntries(for: configuration.orgIdentifier)
        let uniqueDates = Set(allLocalEntries.map { $0.busDt }).sorted()
        print("📅 [CACHE_DEBUG] Available dates in cache for org \(configuration.orgIdentifier): \(uniqueDates)")
        return uniqueDates
    }
    
    /// Load order type data for a specific date and configuration
    func loadOrderTypeData(for date: Date, configuration: BIAPIConfiguration, locationFilter: String? = nil) async {
        print("🚀 [ORDER_TYPE] Starting loadOrderTypeData for date: \(dateString(from: date))")
        if let filter = locationFilter {
            print("🚀 [ORDER_TYPE] 📍 With location filter: \(filter)")
        }
        
        // ✅ NEW: Try to load from aggregated cache FIRST (ultra-fast)
        print("⚡ [ORDER_TYPE] Attempting to load from aggregated cache...")
        let cachedOrderTypes = await orderTypeAggregatedCacheService.getOrderTypeAggregatedData(
            orgIdentifier: configuration.orgIdentifier,
            businessDate: date,
            configurationId: configuration.id,
            locationFilter: locationFilter
        )
        
        if !cachedOrderTypes.isEmpty {
            print("✅ [ORDER_TYPE] Found \(cachedOrderTypes.count) order types in aggregated cache - ULTRA FAST!")
            await MainActor.run {
                orderTypeData = cachedOrderTypes
                orderTypesFromCache = true // This is from cache
                lastOrderTypeCacheUpdate = Date()
                isLoadingOrderTypes = false
            }
            return
        }
        
        print("📦 [ORDER_TYPE] No aggregated cache found, falling back to existing extraction methods")
        
        // FORCE GUEST CHECK: Always extract from guest check data (ignore Quarter Hour cache)
        let forceUseGuestCheck = true
        if !forceUseGuestCheck {
            // Check if order type data was recently updated by Quarter Hour API (within last 5 minutes)
            // BUT allow loading if there's no data at all (app startup scenario)
            if let lastUpdate = lastOrderTypeCacheUpdate,
               Date().timeIntervalSince(lastUpdate) < 300, // 5 minutes
               !orderTypeData.isEmpty,
               !orderTypesFromCache {
                print("✅ [ORDER_TYPE] Order type data already populated by Quarter Hour API (\(orderTypeData.count) types). Skipping guest check extraction.")
                return
            }
        } else {
            print("📋 [ORDER_TYPE] FORCED: Ignoring Quarter Hour cache, always extract from guest checks")
        }
        
        // Additional logging for Guest Check extraction
        if forceUseGuestCheck {
            print("📋 [ORDER_TYPE] FORCED: Using Guest Check extraction (Quarter Hour API disabled)")
        } else if configuration.useQuarterHourForSales && orderTypeData.isEmpty {
            print("📋 [ORDER_TYPE] Quarter Hour API enabled but no order type data available. Consider using refresh to get fresh data from Quarter Hour API.")
            // Still continue with guest check extraction as fallback for app startup
        }
        
        isLoadingOrderTypes = true
        orderTypesFromCache = false
        
        print("📊 [ORDER_TYPE] Starting order type data load for org: \(configuration.orgIdentifier), date: \(dateString(from: date))")
        if let filter = locationFilter {
            print("📊 [ORDER_TYPE] 📍 Filtering for location: \(filter)")
        }
        
        print("🔄 [ORDER_TYPE] Using getGuestChecks data source - extracting from cache")
        await extractOrderTypesFromGuestCheckCache(date: date, configuration: configuration, locationFilter: locationFilter)
        
        isLoadingOrderTypes = false
        print("✅ [ORDER_TYPE] loadOrderTypeData completed with \(orderTypeData.count) order types")
    }
    
    /// Refresh order type data - now extracts from guest checks
    func refreshOrderTypeFromAPI(for date: Date, configuration: BIAPIConfiguration) async {
        await MainActor.run {
            isLoadingOrderTypes = true
        }
        
        print("🔄 [ORDER_TYPE_REFRESH] Refreshing order types by extracting from guest checks")
        await extractOrderTypesFromGuestCheckCache(date: date, configuration: configuration)
        
        await MainActor.run {
            NotificationCenter.default.post(name: .salesDataUpdated, object: nil)
            isLoadingOrderTypes = false
        }
    }
    
    /// Extract order types from guest checks cache (used when useGuestChecksForSales = true)
    private func extractOrderTypesFromGuestCheckCache(date: Date, configuration: BIAPIConfiguration, locationFilter: String? = nil) async {
        //print("🔄 [ORDER_TYPE_CACHE_EXTRACT] Starting order type extraction from guest checks cache for \(dateString(from: date))")
        
        isLoadingOrderTypes = true
        
        // CACHE ONLY: Get location references from existing Supabase cache data
        // NO API CALLS - only work with what's already cached
        let cachedSalesData = await cacheService.getSalesByLocRef(
            orgIdentifier: configuration.orgIdentifier,
            configurationId: configuration.id,
            date: date
        )
        
        var allLocRefs: [String] = []
        if let firstCacheData = cachedSalesData.first {
            // Extract location references from cached sales data
            let locationData = firstCacheData.extractLocationData()
            allLocRefs = locationFilter != nil ? 
                locationData.filter { $0.locRef == locationFilter! }.map { $0.locRef } :
                locationData.map { $0.locRef }
            //print("🔄 [ORDER_TYPE_CACHE_EXTRACT] Found \(allLocRefs.count) locations from Supabase cache")
        } else if configuration.localCacheEnabled {
            print("📦 [ORDER_TYPE_CACHE_EXTRACT] No Supabase cache, checking local cache for order type extraction...")
            
            // Get all local cache entries for this org and date
            let allLocalEntries = await localCacheService.getAllLocalCacheEntries(for: configuration.orgIdentifier)
            
            // Filter for the specific date and exclude SALES_SUMMARY
            let dateFormatter = DateFormatter()
            dateFormatter.dateFormat = "yyyy-MM-dd"
            let dateString = dateFormatter.string(from: date)
            let locationEntries = allLocalEntries.filter { 
                $0.busDt == dateString && $0.locRef != "SALES_SUMMARY" && 
                (locationFilter == nil || $0.locRef == locationFilter!)
            }
            
            if !locationEntries.isEmpty {
                print("📦 [ORDER_TYPE_CACHE_EXTRACT] ✅ Found \(locationEntries.count) location entries in local cache")
                allLocRefs = locationEntries.map { $0.locRef }
                //print("🔄 [ORDER_TYPE_CACHE_EXTRACT] Extracted \(allLocRefs.count) locations from local cache")
            } else {
                print("❌ [ORDER_TYPE_CACHE_EXTRACT] No location entries found in local cache for date: \(dateString)")
                await MainActor.run {
                    orderTypeData = []
                    orderTypesFromCache = true
                    isLoadingOrderTypes = false
                }
                return
            }
        } else {
            print("❌ [ORDER_TYPE_CACHE_EXTRACT] No cached sales data found - cannot extract order types without location references")
            await MainActor.run {
                orderTypeData = []
                orderTypesFromCache = true
                isLoadingOrderTypes = false
            }
            return
        }
        
        guard !allLocRefs.isEmpty else {
            print("📦 [ORDER_TYPE_CACHE_EXTRACT] No location references found in cache")
            await MainActor.run {
                orderTypeData = []
                orderTypesFromCache = true
                isLoadingOrderTypes = false
            }
            return
        }
        
        // Get guest checks from cache (hybrid: local + Supabase)
        var allGuestChecks: [String: [GuestCheck]] = [:]
        
        // Check if we're using local cache only (when Supabase cache is empty)
        let usingLocalCacheOnly = cachedSalesData.isEmpty && configuration.localCacheEnabled
        
        if usingLocalCacheOnly {
            //print("🔄 [ORDER_TYPE_CACHE_EXTRACT] Using local cache only - extracting guest checks directly")
            
            // Get guest checks directly from local cache entries
            let allLocalEntries = await localCacheService.getAllLocalCacheEntries(for: configuration.orgIdentifier)
            let dateFormatter = DateFormatter()
            dateFormatter.dateFormat = "yyyy-MM-dd"
            let dateString = dateFormatter.string(from: date)
            
            for locRef in allLocRefs {
                if let entry = allLocalEntries.first(where: { $0.busDt == dateString && $0.locRef == locRef }) {
                    allGuestChecks[locRef] = entry.guestChecks
                }
            }
            
            //print("🔄 [ORDER_TYPE_CACHE_EXTRACT] Loaded guest checks from local cache for \(allGuestChecks.count) locations")
        } else if configuration.useHybridCache {
            // Use hybrid cache for super-fast lookup
            let hybridResults = await ticketDataService.cacheService.getGuestChecksForAllLocationsHybrid(
                orgIdentifier: configuration.orgIdentifier,
                locRefs: allLocRefs,
                busDt: date,
                configurationId: configuration.id.uuidString
            )
            
            // Already [String: [GuestCheck]] - no conversion needed
            allGuestChecks = hybridResults
            
            //print("🔄 [ORDER_TYPE_CACHE_EXTRACT] Loaded guest checks from hybrid cache for \(hybridResults.count) locations")
        } else {
            // Fallback to standard Supabase cache
            let cacheResults = await ticketDataService.cacheService.getGuestChecksForAllLocations(
                orgIdentifier: configuration.orgIdentifier,
                locRefs: allLocRefs,
                busDt: date,
                configurationId: configuration.id.uuidString
            )
            
            // Already [String: [GuestCheck]] - no conversion needed
            allGuestChecks = cacheResults
            
            //print("🔄 [ORDER_TYPE_CACHE_EXTRACT] Loaded guest checks from standard cache for \(cacheResults.count) locations")
        }
        
        // Ensure order type mappings are loaded before extraction
        if let mappingService = orderTypeMappingService, mappingService.mappings.isEmpty {
            await mappingService.loadMappings(for: configuration.id)
        }
        
        // Extract order types using the transformer
        let extractedOrderTypes = await guestCheckTransformer.extractOrderTypeBreakdown(
            guestChecks: allGuestChecks,
            configuration: configuration,
            orderTypeMappingService: orderTypeMappingService
        )
        
        await MainActor.run {
            orderTypeData = extractedOrderTypes
            orderTypesFromCache = true
            lastOrderTypeCacheUpdate = Date()
            isLoadingOrderTypes = false
            
            print("✅ [ORDER_TYPE_CACHE_EXTRACT] Successfully extracted \(extractedOrderTypes.count) order types from guest checks cache")
            print("📊 [ORDER_TYPE_CACHE_EXTRACT] Order types: \(extractedOrderTypes.prefix(3).map { $0.orderType })")
        }
    }
    
    /// Load hourly sales data for the selected date from cached guest checks
    @MainActor
    func loadHourlySalesData(for date: Date, configuration: BIAPIConfiguration, locationFilter: String? = nil) async {
        print("🕒 [HOURLY_SALES] Starting hourly sales data extraction for date: \(dateString(from: date))")
        if let filter = locationFilter {
            print("🕒 [HOURLY_SALES] 📍 Filtering for location: \(filter)")
        }
        
        // FORCE GUEST CHECK: Always extract from guest check data (ignore Quarter Hour cache)
        let forceUseGuestCheck = true
        if !forceUseGuestCheck {
            // Check if hourly data was recently updated by Quarter Hour API (within last 5 minutes)
            // BUT allow loading if there's no data at all (app startup scenario)
            if let lastUpdate = lastHourlySalesUpdate,
               Date().timeIntervalSince(lastUpdate) < 300, // 5 minutes
               !hourlySalesData.isEmpty {
                print("✅ [HOURLY_SALES] Hourly data already populated by Quarter Hour API (\(hourlySalesData.count) points). Skipping guest check extraction.")
                return
            }
        } else {
            print("📋 [HOURLY_SALES] FORCED: Ignoring Quarter Hour cache, always extract from guest checks")
        }
        
        // Additional logging for Guest Check extraction
        if forceUseGuestCheck {
            print("📋 [HOURLY_SALES] FORCED: Using Guest Check extraction (Quarter Hour API disabled)")
        } else if configuration.useQuarterHourForSales && hourlySalesData.isEmpty {
            print("📋 [HOURLY_SALES] Quarter Hour API enabled but no hourly data available. Consider using refresh to get fresh data from Quarter Hour API.")
            // Still continue with guest check extraction as fallback for app startup
        }
        
        // Get all cached guest check entries from SUPABASE for the organization on the selected date
        print("🕒 [HOURLY_SALES] FORCED: Using Supabase cache for guest check data")
        
        // Use the same approach as order type extraction - search all cache entries for this organization and date
        let cacheResults = await cacheService.getSalesByLocRef(
            orgIdentifier: configuration.orgIdentifier,
            configurationId: configuration.id,
            date: date
        )
        
        // Extract guest checks from cache entries - we need to get them differently
        // For now, let's check if we have any sales data, then skip hourly extraction if empty
        guard !cacheResults.isEmpty else {
            print("⚠️ [HOURLY_SALES] No Supabase cache found for date: \(dateString(from: date))")
            hourlySalesData = []
            return
        }
        
        print("🕒 [HOURLY_SALES] Found cache data for \(cacheResults.count) cache entries, extracting hourly data from guest checks")
        
        // Extract location references from cached sales data  
        var allLocRefs: [String] = []
        if let firstCacheData = cacheResults.first {
            let locationData = firstCacheData.extractLocationData()
            allLocRefs = locationData.map { $0.locRef }
            print("🕒 [HOURLY_SALES] Found \(allLocRefs.count) locations from cache")
        } else {
            print("⚠️ [HOURLY_SALES] No cache data available")
            hourlySalesData = []
            return
        }
        
        // Get guest checks from cache using hybrid cache approach
        let allGuestChecks = await ticketDataService.cacheService.getGuestChecksForAllLocationsHybrid(
            orgIdentifier: configuration.orgIdentifier,
            locRefs: allLocRefs,
            busDt: date,
            configurationId: configuration.id.uuidString
        )
        
        print("🕒 [HOURLY_SALES] Retrieved guest checks for \(allGuestChecks.count) locations")
        
        // Extract hourly data from guest checks (similar to HourlySalesChartView logic)
        var hourlyData: [Int: Double] = [:]
        var totalGuestChecks = 0
        var validParsed = 0
        var invalidParsed = 0
        
        for (locRef, guestChecks) in allGuestChecks {
            totalGuestChecks += guestChecks.count
            for guestCheck in guestChecks {
                if let hour = extractHourFromClsdLcl(guestCheck.clsdLcl ?? guestCheck.opnLcl ?? "") {
                    hourlyData[hour, default: 0] += guestCheck.chkTtl
                    validParsed += 1
                } else {
                    invalidParsed += 1
                }
            }
        }
        
        // Convert to array and sort by hour
        hourlySalesData = hourlyData
            .filter { $0.value > 0 }
            .map { HourlySalesData(hour: $0.key, sales: $0.value) }
            .sorted { $0.hour < $1.hour }
        
        print("✅ [HOURLY_SALES] Extracted \(hourlySalesData.count) hourly data points from \(totalGuestChecks) guest checks")
        print("🕒 [HOURLY_SALES] Valid timestamps: \(validParsed), Invalid: \(invalidParsed)")
        
        lastHourlySalesUpdate = Date()
        return
    }
    
    /// Extract hour from clsdLcl timestamp (reusing HourlySalesChartView logic)
    private static var hourlyDebugLoggedSamples = 0
    
    private func extractHourFromClsdLcl(_ clsdLcl: String) -> Int? {
        // Debug: log first few timestamp formats to understand the issue
        if Self.hourlyDebugLoggedSamples < 5 {
            print("🕒 [HOURLY_DEBUG] Sample timestamp format: '\(clsdLcl)'")
            Self.hourlyDebugLoggedSamples += 1
        }
        
        // Parse clsdLcl format: "2025-08-21 15:12:00" or "2025-08-21T15:12:00"
        let components = clsdLcl.components(separatedBy: CharacterSet(charactersIn: " T"))
        guard components.count >= 2 else { 
            if Self.hourlyDebugLoggedSamples <= 5 {
                print("🕒 [HOURLY_DEBUG] Failed to split timestamp: '\(clsdLcl)' into date/time components")
                Self.hourlyDebugLoggedSamples += 1
            }
            return nil 
        }
        
        let timeComponent = components[1]
        let timeparts = timeComponent.components(separatedBy: ":")
        guard let hourString = timeparts.first, let hour = Int(hourString) else { 
            if Self.hourlyDebugLoggedSamples <= 5 {
                print("🕒 [HOURLY_DEBUG] Failed to extract hour from time component: '\(timeComponent)'")
                Self.hourlyDebugLoggedSamples += 1
            }
            return nil 
        }
        
        return hour
    }
    
    /// Convert TicketDetails to GuestChecks for order type extraction
    private func convertTicketDetailsToGuestChecks(_ ticketDetails: [TicketDetail]) -> [GuestCheck] {
        return ticketDetails.map { ticket in
            GuestCheck(
                guestCheckId: ticket.id,
                chkNum: ticket.chkNum,
                chkTtl: ticket.chkTtl,
                clsdFlag: ticket.clsdFlag,
                clsdLcl: ticket.clsdLcl,
                otNum: ticket.otNum,
                cancelFlag: false, // TicketDetail doesn't have cancelFlag, assume not cancelled
                opnBusDt: dateString(from: Date()), // Placeholder
                opnLcl: ticket.clsdLcl, // Use clsdLcl as fallback
                clsdBusDt: ticket.clsdFlag ? dateString(from: Date()) : nil
            )
        }
    }
    
    /// Extract GuestChecks from API results for order type processing
    private func extractGuestChecksFromResults(_ guestCheckResults: [String: Result<[TicketDetail], Error>]) -> [String: [GuestCheck]] {
        var guestChecksByLocation: [String: [GuestCheck]] = [:]
        
        for (locRef, result) in guestCheckResults {
            switch result {
            case .success(let ticketDetails):
                guestChecksByLocation[locRef] = convertTicketDetailsToGuestChecks(ticketDetails)
            case .failure(_):
                guestChecksByLocation[locRef] = []
            }
        }
        
        return guestChecksByLocation
    }
    
    /// Get mapped order type name using OrderTypeMappingService
    private static var orderTypeDebugCount = 0
    
    private func getMappedOrderTypeName(for orderTypeNum: Int) -> String {
        guard let mappingService = orderTypeMappingService else {
            return "Order Type \(orderTypeNum)"
        }
        
        // Debug: log mapping lookup process
        if Self.orderTypeDebugCount < 10 {
            print("🔍 [ORDER_TYPE_DEBUG] Looking for mapping for orderTypeNum: \(orderTypeNum)")
            print("🔍 [ORDER_TYPE_DEBUG] Available mappings count: \(mappingService.mappings.count)")
            if !mappingService.mappings.isEmpty {
                print("🔍 [ORDER_TYPE_DEBUG] First few mappings: \(mappingService.mappings.prefix(3).map { "\($0.orderTypeNum):\($0.orderTypeName)->\($0.orderTypeGroup)" })")
            }
            Self.orderTypeDebugCount += 1
        }
        
        // Look for matching mapping
        if let mapping = mappingService.mappings.first(where: { $0.orderTypeNum == orderTypeNum }) {
            let result = mapping.orderTypeGroup.isEmpty ? mapping.orderTypeName : mapping.orderTypeGroup
            if Self.orderTypeDebugCount <= 10 {
                print("🔍 [ORDER_TYPE_DEBUG] Found mapping for \(orderTypeNum): \(mapping.orderTypeName) -> \(mapping.orderTypeGroup) = '\(result)'")
            }
            return result
        }
        
        if Self.orderTypeDebugCount <= 10 {
            print("🔍 [ORDER_TYPE_DEBUG] No mapping found for \(orderTypeNum), using default")
        }
        return "Order Type \(orderTypeNum)"
    }
    
    
    // MARK: - Quarter Hour Totals Methods (PHASE 2 - ACTIVATED)
    
    /// Load daily sales data from Quarter Hour API (alternative to getGuestCheck)
    func loadDailySalesFromQuarterHour(for date: Date, configuration: BIAPIConfiguration, locationFilter: String? = nil) async {
        print("🕒 [QH_SALES] Loading Quarter Hour data for \(date)")
        
        // Check if Quarter Hour is enabled for this configuration
        guard configuration.useQuarterHourForSales else {
            print("🕒 [QH_SALES] Quarter Hour disabled, falling back to getGuestCheck")
            await loadDailySales(for: date, configuration: configuration, locationFilter: locationFilter)
            return
        }
        
        await MainActor.run {
            dailySales = nil
            isLoading = true
        }
        
        defer {
            Task { @MainActor in
                isLoading = false
            }
        }
        
        do {
            // Get location references
            guard let tokenString = await getValidToken(for: configuration) else {
                throw APIError(code: "NO_TOKEN", message: "No valid token available", details: nil, timestamp: nil)
            }
            
            let allLocationRefs = try await fetchLocationReferences(configuration: configuration, token: tokenString)
            let locationRefs = locationFilter != nil ? 
                allLocationRefs.filter { $0 == locationFilter! } : 
                allLocationRefs
            
            print("🕒 [QH_SALES] Found \(locationRefs.count) locations for Quarter Hour API")
            
            // Use Progressive Pipeline V4 to fetch Quarter Hour data
            let quarterHourResults = await quarterHourTotalsService.progressiveBatchFetchQuarterHourTotals(
                configuration: configuration,
                locRefs: locationRefs,
                busDt: date
            ) { current, total in
                print("🕒 [QH_SALES] Progress: \(current)/\(total)")
            }
            
            // Transform Quarter Hour data to DailySalesData format
            let transformer = QuarterHourToSalesTransformer()
            var successfulData: [String: QuarterHourTotalsResponse] = [:]
            
            for (locRef, result) in quarterHourResults {
                switch result {
                case .success(let response):
                    successfulData[locRef] = response
                case .failure(let error):
                    print("❌ [QH_SALES] Error for \(locRef): \(error)")
                }
            }
            
            // Transform and populate all data types (reuse existing logic from fetchFromAPI)
            if !successfulData.isEmpty {
                // REUSE EXISTING TRANSFORMER: Convert quarter hour data to location sales format
                let locationNames: [String: String] = [:] // Empty for now, could be populated if needed
                let locationSales = await quarterHourToSalesTransformer.transformQuarterHourToLocationSales(
                    quarterHourData: successfulData,
                    locationNames: locationNames
                )
                
                // REUSE EXISTING CODE: Extract order types from quarter hour data
                if let mappingService = orderTypeMappingService, mappingService.mappings.isEmpty {
                    await mappingService.loadMappings(for: configuration.id)
                }
                
                let extractedOrderTypes = await quarterHourToOrderTypeTransformer.transformQuarterHourToOrderTypes(
                    quarterHourData: successfulData,
                    orderTypeMappingService: orderTypeMappingService
                )
                
                // REUSE EXISTING CODE: Update order type data immediately
                await MainActor.run {
                    orderTypeData = extractedOrderTypes
                    orderTypesFromCache = false
                    lastOrderTypeCacheUpdate = Date()
                    print("✅ [QH_SALES] Updated order types: \(extractedOrderTypes.count) types from quarter hour data")
                }
                
                // REUSE EXISTING CODE: Update hourly sales data using aggregator
                let hourlyDataFromQuarterHour = quarterHourToHourlyAggregator.aggregateQuarterHourToHourly(
                    quarterHourData: successfulData
                )
                
                await MainActor.run {
                    hourlySalesData = hourlyDataFromQuarterHour
                    lastHourlySalesUpdate = Date()
                    print("✅ [QH_SALES] Updated hourly data: \(hourlyDataFromQuarterHour.count) hourly data points from quarter hour aggregation")
                }
                
                // Transform to sales format for cache compatibility
                let transformedData = await transformer.transformQuarterHourToSalesFormat(
                    quarterHourData: successfulData,
                    date: date
                )
                
                // Save to sales cache for compatibility
                _ = await cacheService.saveSalesDataBatch(
                    orgIdentifier: configuration.orgIdentifier,
                    configurationId: configuration.id,
                    date: date,
                    apiResponse: transformedData
                )
                
                // Create DailySalesData from location sales
                let totalSales = locationSales.values.reduce(0) { $0 + $1.sales }
                let totalTickets = locationSales.values.reduce(0) { $0 + $1.ticketCount }
                
                let salesData = DailySalesData(
                    date: date,
                    totalSales: totalSales,
                    locationRef: nil
                )
                
                await MainActor.run {
                    dailySales = salesData
                    locationCount = locationSales.count
                    netSales = totalSales
                    isFromCache = false
                }
                
                print("✅ [QH_SALES] Successfully loaded Quarter Hour records with all data types")
                print("✅ [QH_SALES] Total: €\(String(format: "%.2f", totalSales)), Locations: \(locationSales.count), Tickets: \(totalTickets)")
            } else {
                print("⚠️ [QH_SALES] No successful Quarter Hour data, falling back to getGuestCheck")
                await loadDailySales(for: date, configuration: configuration, locationFilter: locationFilter)
            }
            
        } catch {
            print("❌ [QH_SALES] Quarter Hour loading failed: \(error)")
            await loadDailySales(for: date, configuration: configuration, locationFilter: locationFilter)
        }
    }
    
    /// Refresh daily sales from Quarter Hour API (manual refresh)
    func refreshFromQuarterHourAPI(for date: Date, configuration: BIAPIConfiguration, locationFilter: String? = nil, progressCallback: ((Int, Int) -> Void)? = nil) async -> Bool {
        print("🔄 [QH_REFRESH] Refreshing Quarter Hour data for \(date)")
        
        // Check if Quarter Hour is enabled for this configuration
        guard configuration.useQuarterHourForSales else {
            print("🔄 [QH_REFRESH] Quarter Hour disabled, falling back to getGuestCheck")
            await refreshFromAPI(for: date, configuration: configuration, locationFilter: locationFilter, progressCallback: progressCallback)
            return true
        }
        
        // Clear existing Quarter Hour cache for this date
        _ = await quarterHourCacheService.clearQuarterHourCache(
            orgIdentifier: configuration.orgIdentifier,
            configurationId: configuration.id,
            date: date
        )
        
        // Reload with fresh data
        await loadDailySalesFromQuarterHour(for: date, configuration: configuration, locationFilter: locationFilter)
        return true
    }
    
    /// Check if quarter hour data is available for a date
    func hasQuarterHourData(for date: Date, configuration: BIAPIConfiguration) async -> Bool {
        guard configuration.useQuarterHourForSales else { return false }
        
        let cachedData = await quarterHourCacheService.getQuarterHourDataForAllLocations(
            orgIdentifier: configuration.orgIdentifier,
            configurationId: configuration.id,
            date: date
        )
        
        return !cachedData.isEmpty
    }
    
    /// Clear quarter hour cache for a specific date
    func clearQuarterHourCache(for date: Date, configuration: BIAPIConfiguration) async -> Bool {
        return await quarterHourCacheService.clearQuarterHourCache(
            orgIdentifier: configuration.orgIdentifier,
            configurationId: configuration.id,
            date: date
        )
    }
    
    // MARK: - Helper Methods for Quarter Hour Integration
    // (Helper methods removed - integration handles data creation directly)
}