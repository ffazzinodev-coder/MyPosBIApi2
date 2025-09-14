import Foundation
import SwiftUI

@MainActor
class TicketDataService: ObservableObject {
    @Published var isLoading = false
    @Published var error: String?
    
    let tokenService: BIAPITokenService
    let cacheService: TicketCacheService
    let metricsService: PerformanceMetricsService
    private let emptyLocationAnalysisService = EmptyLocationAnalysisService()
    
    init(tokenService: BIAPITokenService) {
        self.tokenService = tokenService
        self.cacheService = TicketCacheService()
        self.metricsService = PerformanceMetricsService()
    }
    
    /// Fetch guest checks for a specific location and date with cache support
    func fetchGuestChecks(
        configuration: BIAPIConfiguration,
        locRef: String,
        busDt: Date
    ) async -> Result<[TicketDetail], Error> {
        // Check cache first
        if let cachedData = await cacheService.getGuestChecksFromCache(
            orgIdentifier: configuration.orgIdentifier,
            locRef: locRef,
            busDt: busDt,
            configurationId: configuration.id.uuidString
        ) {
            // Get valid token (reuse existing, don't regenerate)
            guard let token = await getValidToken(for: configuration) else {
                return .failure(TicketDataError.authenticationFailed)
            }
            
            // Call API with changedSinceUTC for real-time updates
            return await performGuestChecksAPI(
                configuration: configuration,
                token: token,
                locRef: locRef,
                busDt: busDt,
                changedSinceUTC: cachedData.curUTC
            )
        } else {
            // Get valid token (reuse existing, don't regenerate)
            guard let token = await getValidToken(for: configuration) else {
                return .failure(TicketDataError.authenticationFailed)
            }
            
            // First time call without changedSinceUTC
            return await performGuestChecksAPI(
                configuration: configuration,
                token: token,
                locRef: locRef,
                busDt: busDt,
                changedSinceUTC: nil
            )
        }
    }
    
    // MARK: - Cache Management
    
    /// Elimina la cache per una specifica location e data
    /// Usa quando: i dati potrebbero essere obsoleti o corrotti
    func clearCacheForLocation(
        configuration: BIAPIConfiguration,
        locRef: String,
        busDt: Date
    ) async {
        do {
            try await cacheService.deleteGuestChecksCache(
                orgIdentifier: configuration.orgIdentifier,
                locRef: locRef,
                busDt: busDt,
                configurationId: configuration.id.uuidString
            )
        } catch {
            // Silently handle cache clear error
        }
    }
    
    /// Elimina tutta la cache per un'organizzazione
    /// ⚠️ ATTENZIONE: La cache è condivisa tra utenti con la stessa org_identifier
    /// Usa SOLO per: debugging, manutenzione, o reset forzato in casi estremi
    /// NON usare per: logout, cambio configurazione, o reset normale
    func clearAllCacheForOrganization(_ orgIdentifier: String) async {
        do {
            try await cacheService.deleteAllCacheForOrganization(orgIdentifier)
        } catch {
            // Silently handle organization cache clear error
        }
    }
    
    // MARK: - Private Methods
    
    /// Get a valid authentication token for the configuration (reuse existing)
    private func getValidToken(for configuration: BIAPIConfiguration) async -> String? {
        // First, try to find an existing valid token for this configuration
        if let existingToken = findValidTokenForConfiguration(configuration) {
            //print("🔑 [TICKET_API] Using existing valid token for configuration: \(configuration.configurationName)")
            return existingToken.accessToken
        }
        
        // If no valid token exists, authenticate with saved credentials
        print("🔑 [TICKET_API] No valid token found, authenticating with saved credentials...")
        let authSuccess = await tokenService.authenticateWithSavedCredentials(for: configuration)
        
        if authSuccess, let newToken = tokenService.currentToken {
            print("🔑 [TICKET_API] ✅ Authentication successful, using new token")
            return newToken.accessToken
        } else {
            print("🔑 [TICKET_API] ❌ Authentication failed for configuration: \(configuration.configurationName)")
            return nil
        }
    }
    
    /// Find a valid token for the given configuration
    private func findValidTokenForConfiguration(_ configuration: BIAPIConfiguration) -> BIAPIToken? {
        for token in tokenService.tokens {
            if token.configurationId == configuration.id && 
               token.isValid && 
               !token.isExpired {
                return token
            }
        }
        return nil
    }
    
    /// Perform the actual API call to getGuestChecks
    private func performGuestChecksAPI(
        configuration: BIAPIConfiguration,
        token: String,
        locRef: String,
        busDt: Date,
        changedSinceUTC: String? = nil
    ) async -> Result<[TicketDetail], Error> {
        
        let endpoint = "\(configuration.fullAPIBaseURL)/getGuestChecks"
        
        guard let url = URL(string: endpoint) else {
            print("🎫 [TICKET_API] ❌ Invalid URL: \(endpoint)")
            return .failure(TicketDataError.invalidResponse)
        }
        
        // Format date for API
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let busDtString = dateFormatter.string(from: busDt)
        
        // Prepare request body with optional changedSinceUTC
        let requestBody = GuestChecksRequest(
            applicationName: configuration.orgIdentifier,
            busDt: busDtString,
            locRef: locRef,
            include: "curUTC, locRef, guestChecks.guestCheckId,guestChecks.chkNum, guestChecks.opnBusDt, guestChecks.opnLcl, guestChecks.clsdBusDt, guestChecks.clsdLcl, guestChecks.clsdFlag, guestChecks.chkTtl, guestChecks.otNum, guestChecks.cancelFlag",
            changedSinceUTC: changedSinceUTC
        )
        

        
        do {
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            
            let jsonData = try JSONEncoder().encode(requestBody)
            request.httpBody = jsonData
            

            
            let (data, response) = try await URLSession.shared.data(for: request)
            
            // Check HTTP response
            if let httpResponse = response as? HTTPURLResponse {
                if httpResponse.statusCode != 200 {
                    return .failure(TicketDataError.networkError)
                }
            }
            
            // Decode response
            let guestCheckResponse = try JSONDecoder().decode(GuestCheckResponse.self, from: data)
            
            // Check if we have new data to process
            if guestCheckResponse.guestChecks.isEmpty {
                
                // Return cached data if available
                if let cachedData = await cacheService.getGuestChecksFromCache(
                    orgIdentifier: configuration.orgIdentifier,
                    locRef: locRef,
                    busDt: busDt,
                    configurationId: configuration.id.uuidString
                ) {
                    let tickets = cachedData.guestChecks.map { TicketDetail(from: $0) }
                    return .success(tickets)
                } else {
                    // No cache and no new data
                    return .success([])
                }
            }
            
            // Aggregate existing cache data with new data
            var allGuestChecks = guestCheckResponse.guestChecks
            
            if let cachedData = await cacheService.getGuestChecksFromCache(
                orgIdentifier: configuration.orgIdentifier,
                locRef: locRef,
                busDt: busDt,
                configurationId: configuration.id.uuidString
            ) {
                // Merge cached data with new data, avoiding duplicates
                let existingIds = Set(cachedData.guestChecks.map { $0.guestCheckId })
                let newChecks = guestCheckResponse.guestChecks.filter { !existingIds.contains($0.guestCheckId) }
                
                allGuestChecks = cachedData.guestChecks + newChecks
            }
            
            // Save aggregated data to cache
            do {
                try await cacheService.saveGuestChecks(
                    orgIdentifier: configuration.orgIdentifier,
                    locRef: locRef,
                    busDt: busDt,
                    curUTC: guestCheckResponse.curUTC,
                    guestChecks: allGuestChecks,
                    configurationId: configuration.id.uuidString
                )
            } catch {
                // Continue anyway, don't fail the request
            }
            
            // Filter out cancelled tickets before conversion  
            let validGuestChecks = allGuestChecks.filter { !$0.cancelFlag }
            
            // Return aggregated data (only valid tickets)
            let tickets = validGuestChecks.map { TicketDetail(from: $0) }
            
            return .success(tickets)
            
        } catch is DecodingError {
            return .failure(TicketDataError.invalidResponse)
        } catch {
            return .failure(TicketDataError.networkError)
        }
    }
    
    /// Fetch POS Journal Log Details for a specific guest check
    func fetchJournalLogDetails(
        configuration: BIAPIConfiguration,
        locRef: String,
        busDt: Date,
        guestCheckId: Int
    ) async -> Result<JournalLogResponse, Error> {
        // Get valid token
        guard let token = await getValidToken(for: configuration) else {
            return .failure(TicketDataError.authenticationFailed)
        }
        
        let endpoint = "\(configuration.fullAPIBaseURL)/getPOSJournalLogDetails"
        
        guard let url = URL(string: endpoint) else {
            return .failure(TicketDataError.invalidResponse)
        }
        
        // Format date for API
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let busDtString = dateFormatter.string(from: busDt)
        
        // Prepare request body
        let requestBody = JournalLogRequest(
            applicationName: configuration.orgIdentifier,
            busDt: busDtString,
            locRef: locRef,
            searchCriteria: "where (equals(revenueCenters.logDetails.guestCheckId, \(guestCheckId)))"
        )
        

        
        do {
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            
            let jsonData = try JSONEncoder().encode(requestBody)
            request.httpBody = jsonData
            

            
            let (data, response) = try await URLSession.shared.data(for: request)
            
            // Check HTTP response
            if let httpResponse = response as? HTTPURLResponse {
                if httpResponse.statusCode != 200 {
                    return .failure(TicketDataError.networkError)
                }
            }
            
            // For now, return raw JSON data - we'll create proper models next
            let jsonResponse = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
            let journalResponse = JournalLogResponse(rawData: jsonResponse)
            
            return .success(journalResponse)
            
        } catch {
            return .failure(TicketDataError.networkError)
        }
    }
    
    /// OPTIMIZED V4: Progressive Pipeline with streaming database writes
    func progressiveBatchFetchGuestChecks(
        configuration: BIAPIConfiguration,
        locRefs: [String],
        busDt: Date,
        progressCallback: ((Int, Int) -> Void)? = nil
    ) async -> [String: Result<[TicketDetail], Error>] {
        
        print("🚀 [PROGRESSIVE_V4] Starting streaming pipeline for \(locRefs.count) locations")
        let overallStartTime = CFAbsoluteTimeGetCurrent()
        
        // Get token once
        guard let token = await getValidToken(for: configuration) else {
            let authError = TicketDataError.authenticationFailed
            return Dictionary(uniqueKeysWithValues: locRefs.map { ($0, .failure(authError)) })
        }
        
        // Concurrent execution with immediate caching
        var finalResults: [String: Result<[TicketDetail], Error>] = [:]
        
        await withTaskGroup(of: (String, Result<[TicketDetail], Error>).self) { group in
            for locRef in locRefs {
                group.addTask {
                    return await self.processLocationProgressively(
                        configuration: configuration,
                        token: token,
                        locRef: locRef,
                        busDt: busDt
                    )
                }
            }
            
            // Collect results as they complete (streaming)
            for await (locRef, result) in group {
                finalResults[locRef] = result
                let completed = finalResults.count
                let total = locRefs.count
                print("🚀 [PROGRESSIVE_V4] Completed \(completed)/\(total) locations")
                
                // Report progress to callback
                progressCallback?(completed, total)
            }
        }
        
        let totalTime = CFAbsoluteTimeGetCurrent() - overallStartTime
        
        // Calculate performance metrics
        let successCount = finalResults.values.compactMap { result in
            if case .success = result { return 1 } else { return nil }
        }.count
        let failureCount = locRefs.count - successCount
        
        // For progressive pipeline, cache hits are harder to track precisely since they're done individually
        // We'll estimate based on immediate returns vs API calls
        let estimatedCacheHits = finalResults.values.compactMap { result in
            if case .success(let tickets) = result, !tickets.isEmpty { return 1 } else { return nil }
        }.count
        let estimatedCacheMisses = locRefs.count - estimatedCacheHits
        
        // Record performance metrics
        metricsService.recordPerformanceSnapshot(
            executionTime: totalTime,
            locationsProcessed: locRefs.count,
            successfulLocations: successCount,
            failedLocations: failureCount,
            cacheHits: estimatedCacheHits,
            cacheMisses: estimatedCacheMisses,
            pipelineType: .optimized
        )
        
        print("🚀 [PROGRESSIVE_V4] ✅ STREAMING PIPELINE COMPLETE: \(locRefs.count) locations in \(String(format: "%.3f", totalTime))s")
        print("🚀 [PROGRESSIVE_V4] - Successful locations: \(successCount)/\(locRefs.count)")
        print("🚀 [PROGRESSIVE_V4] - Estimated cache efficiency: \(estimatedCacheHits) hits, \(estimatedCacheMisses) misses")
        
        // Note: Empty location analysis removed in simplified implementation
        
        return finalResults
    }
    
    /// Process single location with immediate caching
    private func processLocationProgressively(
        configuration: BIAPIConfiguration,
        token: String,
        locRef: String,
        busDt: Date
    ) async -> (String, Result<[TicketDetail], Error>) {
        
        // 1. Quick cache lookup (always hybrid cache)
        let cachedData: (curUTC: String?, guestChecks: [GuestCheck])?
        cachedData = await cacheService.getGuestChecksFromHybridCache(
            orgIdentifier: configuration.orgIdentifier,
            locRef: locRef,
            busDt: busDt,
            configurationId: configuration.id.uuidString
        )
        
        let changedSinceUTC = cachedData?.curUTC
        
        // 2. Oracle API call with retry logic
        let oracleResult = await performSingleGuestChecksAPIWithRetry(
            configuration: configuration,
            token: token,
            locRef: locRef,
            busDt: busDt,
            changedSinceUTC: changedSinceUTC
        )
        
        // 3. Process result and cache immediately
        switch oracleResult {
        case .success(let (newCurUTC, newGuestChecks)):
            if newGuestChecks.isEmpty {
                // No new data, return cached
                if let cached = cachedData {
                    let tickets = cached.guestChecks.map { TicketDetail(from: $0) }
                    return (locRef, .success(tickets))
                } else {
                    return (locRef, .success([]))
                }
            } else {
                // Merge and cache immediately (non-blocking)
                var allGuestChecks = newGuestChecks
                
                if let cached = cachedData {
                    let existingIds = Set(cached.guestChecks.map { $0.guestCheckId })
                    let newChecks = newGuestChecks.filter { !existingIds.contains($0.guestCheckId) }
                    allGuestChecks = cached.guestChecks + newChecks
                }
                
                // IMMEDIATE caching (fire-and-forget)
                Task {
                    // Always use hybrid cache
                    try? await cacheService.saveGuestChecksHybrid(
                        orgIdentifier: configuration.orgIdentifier,
                        locRef: locRef,
                        busDt: busDt,
                        curUTC: newCurUTC,
                        guestChecks: allGuestChecks,
                        configurationId: configuration.id.uuidString
                    )
                }
                
                // Filter out cancelled tickets before conversion  
                let validGuestChecks = allGuestChecks.filter { !$0.cancelFlag }
                
                let tickets = validGuestChecks.map { TicketDetail(from: $0) }
                return (locRef, .success(tickets))
            }
        case .failure(let error):
            // Return cached data on error if available
            if let cached = cachedData {
                let tickets = cached.guestChecks.map { TicketDetail(from: $0) }
                return (locRef, .success(tickets))
            } else {
                return (locRef, .failure(error))
            }
        }
    }

    /// Single Oracle API call (extracted from original logic)
    private func performSingleGuestChecksAPI(
        configuration: BIAPIConfiguration,
        token: String,
        locRef: String,
        busDt: Date,
        changedSinceUTC: String? = nil
    ) async -> Result<(String, [GuestCheck]), Error> {
        
        let endpoint = "\(configuration.fullAPIBaseURL)/getGuestChecks"
        
        guard let url = URL(string: endpoint) else {
            return .failure(TicketDataError.invalidResponse)
        }
        
        // Format date for API
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let busDtString = dateFormatter.string(from: busDt)
        
        // Prepare request body
        let requestBody = GuestChecksRequest(
            applicationName: configuration.orgIdentifier,
            busDt: busDtString,
            locRef: locRef,
            include: "curUTC, locRef, guestChecks.guestCheckId,guestChecks.chkNum, guestChecks.opnBusDt, guestChecks.opnLcl, guestChecks.clsdBusDt, guestChecks.clsdLcl, guestChecks.clsdFlag, guestChecks.chkTtl, guestChecks.otNum, guestChecks.cancelFlag",
            changedSinceUTC: changedSinceUTC
        )
        
        do {
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            
            let jsonData = try JSONEncoder().encode(requestBody)
            request.httpBody = jsonData
            
            let (data, response) = try await URLSession.shared.data(for: request)
            
            // Check HTTP response
            if let httpResponse = response as? HTTPURLResponse {
                if httpResponse.statusCode != 200 {
                    return .failure(TicketDataError.networkError)
                }
            }
            
            // Decode response
            let guestCheckResponse = try JSONDecoder().decode(GuestCheckResponse.self, from: data)
            
            return .success((guestCheckResponse.curUTC, guestCheckResponse.guestChecks))
            
        } catch is DecodingError {
            return .failure(TicketDataError.invalidResponse)
        } catch {
            return .failure(TicketDataError.networkError)
        }
    }
    
    /// Oracle API call with retry logic for network errors
    private func performSingleGuestChecksAPIWithRetry(
        configuration: BIAPIConfiguration,
        token: String,
        locRef: String,
        busDt: Date,
        changedSinceUTC: String? = nil,
        maxRetries: Int = 3
    ) async -> Result<(String, [GuestCheck]), Error> {
        
        for attempt in 1...maxRetries {
            let result = await performSingleGuestChecksAPI(
                configuration: configuration,
                token: token,
                locRef: locRef,
                busDt: busDt,
                changedSinceUTC: changedSinceUTC
            )
            
            switch result {
            case .success:
                // Success on first try or retry - return immediately
                if attempt > 1 {
                    print("✅ [RETRY] Location \(locRef) succeeded on attempt \(attempt)")
                }
                return result
                
            case .failure(let error):
                if case TicketDataError.networkError = error, attempt < maxRetries {
                    // Network error and we have retries left - retry with exponential backoff
                    let backoffDelay = Double(attempt * attempt) * 0.5 // 0.5s, 2s, 4.5s
                    print("⚠️ [RETRY] Location \(locRef) failed (attempt \(attempt)/\(maxRetries)), retrying in \(backoffDelay)s...")
                    
                    try? await Task.sleep(nanoseconds: UInt64(backoffDelay * 1_000_000_000))
                    continue
                } else {
                    // Non-network error or max retries reached - return the error
                    if attempt > 1 {
                        print("❌ [RETRY] Location \(locRef) failed after \(attempt) attempts: \(error)")
                    }
                    return result
                }
            }
        }
        
        // This should never be reached, but Swift requires it
        return .failure(TicketDataError.networkError)
    }
    
    // MARK: - Cleanup Methods
    
    /// Clear all service state and cache for specific user (SAFE logout option)
    func clearAllDataForUser(userId: String, orgIdentifiers: [String]) async {
        print("🧹 [TICKET_SERVICE] Clearing service state and cache for user: \(userId)")
        isLoading = false
        error = nil
        
        // Clear token service
        tokenService.clearAllTokens()
        
        // Clear cache service for specific user/organizations only
        await cacheService.clearCacheForUser(userId: userId, orgIdentifiers: orgIdentifiers)
        
        print("🧹 [TICKET_SERVICE] ✅ User-specific service state and cache cleared successfully")
    }
    
    /// Clear only local state, preserve all Supabase cache data (NO CACHE CLEARING)
    func clearLocalStateOnly() {
        print("🧹 [TICKET_SERVICE] Clearing local state only - preserving all cache data")
        isLoading = false
        error = nil
        
        // Clear token service (local tokens only)
        tokenService.clearAllTokens()
        
        print("🧹 [TICKET_SERVICE] ✅ Local state cleared successfully (all cache data preserved)")
    }
    
    // MARK: - Empty Location Analysis
    
    /// Analyze and track locations without sales data for technical analysis
    private func performEmptyLocationAnalysis(
        configuration: BIAPIConfiguration,
        locRefs: [String],
        busDt: Date,
        finalResults: [String: Result<[TicketDetail], Error>]
    ) async {
        do {
            // First, fetch all location names in one API call
            guard let token = await getValidToken(for: configuration) else {
                print("❌ [EMPTY_LOCATIONS] No valid token for location names fetch")
                return
            }
            
            let locationNames = try await fetchLocationNames(
                configuration: configuration,
                token: token
            )
            
            print("📊 [EMPTY_LOCATIONS] Fetched \(locationNames.count) location names from API")
            
            // Identify locations without sales data (empty results or errors)
            var emptyLocations: [EmptyLocationEntry] = []
            
            for locRef in locRefs {
                if let result = finalResults[locRef] {
                    switch result {
                    case .success(let tickets):
                        if tickets.isEmpty {
                            // Location exists but has no sales data
                            emptyLocations.append(EmptyLocationEntry(
                                locRef: locRef,
                                locationName: locationNames[locRef]
                            ))
                        }
                    case .failure(_):
                        // Location had an error - also consider it "empty" for analysis
                        emptyLocations.append(EmptyLocationEntry(
                            locRef: locRef,
                            locationName: locationNames[locRef]
                        ))
                    }
                } else {
                    // Location was not processed at all
                    emptyLocations.append(EmptyLocationEntry(
                        locRef: locRef,
                        locationName: locationNames[locRef]
                    ))
                }
            }
            
            if emptyLocations.isEmpty {
                print("📊 [EMPTY_LOCATIONS] ✅ All locations have sales data - no empty locations found")
                return
            }
            
            print("📊 [EMPTY_LOCATIONS] Found \(emptyLocations.count) locations without sales data out of \(locRefs.count) total")
            
            // Clear existing analysis for this date/org to avoid duplicates
            try await emptyLocationAnalysisService.clearExistingAnalysis(
                orgIdentifier: configuration.orgIdentifier,
                businessDate: busDt
            )
            
            // Save the empty locations analysis
            try await emptyLocationAnalysisService.saveEmptyLocations(
                emptyLocations: emptyLocations,
                orgIdentifier: configuration.orgIdentifier,
                businessDate: busDt
            )
            
            // Log some examples for debugging
            let exampleCount = min(5, emptyLocations.count)
            let examples = Array(emptyLocations.prefix(exampleCount))
            print("📊 [EMPTY_LOCATIONS] Example empty locations: \(examples.map { $0.locRef }.joined(separator: ", "))")
            
        } catch {
            print("❌ [EMPTY_LOCATIONS] Failed to save analysis: \(error.localizedDescription)")
        }
    }
    
    /// Fetch location names for all location references using getLocationDimensions API
    private func fetchLocationNames(configuration: BIAPIConfiguration, token: String) async throws -> [String: String] {
        var locationNames: [String: String] = [:]
        
        // Get location details from the same endpoint we use for references
        let endpoint = "\(configuration.fullAPIBaseURL)/getLocationDimensions"
        
        guard let url = URL(string: endpoint) else {
            throw TicketDataError.invalidResponse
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
            throw TicketDataError.networkError
        }
        
        // Parse the response to extract location names
        if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
           let locations = json["locations"] as? [[String: Any]] {
            
            for location in locations {
                if let locRef = location["locRef"] as? String,
                   let name = location["name"] as? String,
                   let active = location["active"] as? Bool,
                   active {
                    
                    // Apply blacklist filter using the same logic as LocationService
                    let shouldExclude = configuration.locRefBlacklist.contains { blacklistItem in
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
                    
                    if !shouldExclude {
                        locationNames[locRef] = name
                    }
                }
            }
        }
        
        print("📍 [LOCATION_NAMES] Fetched \(locationNames.count) location names (after blacklist filter)")
        return locationNames
    }
}
