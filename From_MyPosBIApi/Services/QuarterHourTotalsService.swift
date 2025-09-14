import Foundation
import SwiftUI

/// Service for fetching and processing getOrderTypeQuarterHourTotals from Oracle BIAPI
/// Implements V4 Progressive Pipeline pattern for optimal performance
@MainActor
class QuarterHourTotalsService: ObservableObject {
    
    // MARK: - Published Properties
    
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var lastDataUpdate: Date?
    
    // MARK: - Dependencies
    
    private let tokenService: BIAPITokenService
    private let cacheService: QuarterHourCacheService
    
    // MARK: - Initialization
    
    init(tokenService: BIAPITokenService, cacheService: QuarterHourCacheService) {
        self.tokenService = tokenService
        self.cacheService = cacheService
    }
    
    // MARK: - Progressive Pipeline V4 Implementation
    
    /// Fetch quarter hour totals for multiple locations using Progressive Pipeline V4 pattern
    /// Replicates the proven performance strategy from TicketDataService
    func progressiveBatchFetchQuarterHourTotals(
        configuration: BIAPIConfiguration,
        locRefs: [String],
        busDt: Date,
        progressCallback: ((Int, Int) -> Void)? = nil
    ) async -> [String: Result<QuarterHourTotalsResponse, Error>] {
        
        print("🚀 [QUARTER_HOUR_V4] Starting Progressive Pipeline for \(locRefs.count) locations")
        let startTime = CFAbsoluteTimeGetCurrent()
        
        isLoading = true
        errorMessage = nil
        
        // Get valid authentication token
        guard let token = await getValidToken(for: configuration) else {
            await MainActor.run {
                errorMessage = "Authentication failed - unable to get valid token"
                isLoading = false
            }
            return [:]
        }
        
        var results: [String: Result<QuarterHourTotalsResponse, Error>] = [:]
        let batchSize = configuration.batchSize
        
        // Split locations into batches for parallel processing
        let batches = locRefs.chunked(into: batchSize)
        print("🚀 [QUARTER_HOUR_V4] Processing \(batches.count) batches of \(batchSize) locations each")
        
        for (batchIndex, batch) in batches.enumerated() {
            print("🚀 [QUARTER_HOUR_V4] Processing batch \(batchIndex + 1)/\(batches.count)")
            
            await withTaskGroup(of: (String, Result<QuarterHourTotalsResponse, Error>).self) { group in
                // Process each location in the batch concurrently
                for locRef in batch {
                    group.addTask {
                        let result = await self.fetchQuarterHourTotals(
                            configuration: configuration,
                            locRef: locRef,
                            busDt: busDt,
                            token: token
                        )
                        return (locRef, result)
                    }
                }
                
                // Collect results from the batch
                for await (locRef, result) in group {
                    results[locRef] = result
                    
                    // Update progress callback
                    let completed = results.count
                    await MainActor.run {
                        progressCallback?(completed, locRefs.count)
                    }
                }
            }
            
            // Small delay between batches to avoid overwhelming the API
            if batchIndex < batches.count - 1 {
                try? await Task.sleep(nanoseconds: 100_000_000) // 0.1 second
            }
        }
        
        let totalTime = CFAbsoluteTimeGetCurrent() - startTime
        let successCount = results.values.compactMap { result in
            switch result {
            case .success: return 1
            case .failure: return nil
            }
        }.count
        
        print("🚀 [QUARTER_HOUR_V4] ✅ Progressive Pipeline completed in \(String(format: "%.3f", totalTime))s")
        print("🚀 [QUARTER_HOUR_V4] Success rate: \(successCount)/\(locRefs.count) locations")
        
        await MainActor.run {
            isLoading = false
            lastDataUpdate = Date()
        }
        
        return results
    }
    
    // MARK: - Individual Location Fetch
    
    /// Fetch quarter hour totals for a single location
    private func fetchQuarterHourTotals(
        configuration: BIAPIConfiguration,
        locRef: String,
        busDt: Date,
        token: String
    ) async -> Result<QuarterHourTotalsResponse, Error> {
        
        do {
            let endpoint = "\(configuration.fullAPIBaseURL)/getOrderTypeQuarterHourTotals"
            
            guard let url = URL(string: endpoint) else {
                throw APIError(code: "INVALID_URL", message: "Invalid quarter hour totals URL", details: nil, timestamp: nil)
            }
            
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            
            // Prepare request payload
            let dateFormatter = DateFormatter()
            dateFormatter.dateFormat = "yyyy-MM-dd"
            let dateString = dateFormatter.string(from: busDt)
            
            let payload: [String: String] = [
                "locRef": locRef,
                "busDt": dateString
            ]
            
            let jsonData = try JSONSerialization.data(withJSONObject: payload)
            request.httpBody = jsonData
            
            // Make the API call
            let (data, response) = try await URLSession.shared.data(for: request)
            
            guard let httpResponse = response as? HTTPURLResponse else {
                throw APIError(code: "INVALID_RESPONSE", message: "Invalid HTTP response", details: nil, timestamp: nil)
            }
            
            guard httpResponse.statusCode == 200 else {
                let errorBody = String(data: data, encoding: .utf8) ?? "Unknown error"
                throw APIError(
                    code: "API_ERROR",
                    message: "Quarter hour totals request failed with status \(httpResponse.statusCode)",
                    details: errorBody,
                    timestamp: nil
                )
            }
            
            // Parse response
            let quarterHourResponse = try JSONDecoder().decode(QuarterHourTotalsResponse.self, from: data)
            
            // Cache the response for future use
            _ = await cacheService.saveQuarterHourTotals(
                orgIdentifier: configuration.orgIdentifier,
                configurationId: configuration.id,
                locRef: locRef,
                date: busDt,
                response: quarterHourResponse
            )
            
            return .success(quarterHourResponse)
            
        } catch {
            print("❌ [QUARTER_HOUR_V4] Error fetching quarter hour totals for \(locRef): \(error)")
            return .failure(error)
        }
    }
    
    // MARK: - Authentication
    
    /// Get a valid authentication token for the configuration
    private func getValidToken(for configuration: BIAPIConfiguration) async -> String? {
        // Try to find an existing valid token
        if let existingToken = findValidTokenForConfiguration(configuration) {
            print("🔑 Using existing valid token for configuration: \(configuration.configurationName)")
            return existingToken.accessToken
        }
        
        // If no valid token exists, authenticate with saved credentials
        print("🔑 No valid token found, authenticating with saved credentials...")
        let authSuccess = await tokenService.authenticateWithSavedCredentials(for: configuration)
        
        if authSuccess, let newToken = tokenService.currentToken {
            print("🔑 ✅ Authentication successful, using new token")
            return newToken.accessToken
        } else {
            print("🔑 ❌ Authentication failed for configuration: \(configuration.configurationName)")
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
    
    // MARK: - High-Level API
    
    /// Fetch and cache quarter hour totals for all locations in a configuration
    func refreshQuarterHourTotalsForAllLocations(
        configuration: BIAPIConfiguration,
        date: Date,
        progressCallback: ((Int, Int) -> Void)? = nil
    ) async -> Bool {
        
        do {
            // Get all location references for this configuration
            let locationRefs = try await fetchLocationReferences(configuration: configuration)
            
            print("🔄 [QUARTER_HOUR_REFRESH] Fetching quarter hour totals for \(locationRefs.count) locations")
            
            // Use Progressive Pipeline V4 to fetch all data
            let results = await progressiveBatchFetchQuarterHourTotals(
                configuration: configuration,
                locRefs: locationRefs,
                busDt: date,
                progressCallback: progressCallback
            )
            
            let successCount = results.values.compactMap { result in
                switch result {
                case .success: return 1
                case .failure: return nil
                }
            }.count
            
            let successRate = Double(successCount) / Double(locationRefs.count)
            print("🔄 [QUARTER_HOUR_REFRESH] ✅ Completed with \(String(format: "%.1f", successRate * 100))% success rate")
            
            return successRate > 0.8 // Consider successful if >80% of locations succeeded
            
        } catch {
            print("❌ [QUARTER_HOUR_REFRESH] Failed to refresh quarter hour totals: \(error)")
            await MainActor.run {
                errorMessage = "Failed to refresh quarter hour data: \(error.localizedDescription)"
            }
            return false
        }
    }
    
    // MARK: - Location References
    
    /// Fetch location references for the configuration (reusing existing logic)
    private func fetchLocationReferences(configuration: BIAPIConfiguration) async throws -> [String] {
        // Get valid token
        guard let token = await getValidToken(for: configuration) else {
            throw APIError(code: "AUTH_ERROR", message: "Unable to authenticate", details: nil, timestamp: nil)
        }
        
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
            throw APIError(code: "API_ERROR", message: "Failed to fetch location references", details: nil, timestamp: nil)
        }
        
        let jsonResponse = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        var locationRefs: [String] = []
        
        if let locations = jsonResponse?["locations"] as? [[String: Any]] {
            for location in locations {
                if let locRef = location["locRef"] as? String,
                   let name = location["name"] as? String,
                   let active = location["active"] as? Bool, active == true {
                    
                    // Apply same blacklist logic as existing implementation
                    let shouldExclude = configuration.locRefBlacklist.contains { blacklistItem in
                        return locRef.localizedCaseInsensitiveContains(blacklistItem) ||
                               name.localizedCaseInsensitiveContains(blacklistItem)
                    }
                    
                    if !shouldExclude {
                        locationRefs.append(locRef)
                    }
                }
            }
        }
        
        return locationRefs
    }
}

// MARK: - Data Models

/// Response model for getOrderTypeQuarterHourTotals API
struct QuarterHourTotalsResponse: Codable {
    let locRef: String
    let busDt: String
    let revenueCenters: [QuarterHourRevenueCenter]
}

/// Revenue center containing quarter hour data
struct QuarterHourRevenueCenter: Codable {
    let rvcNum: Int
    let quarterHours: [QuarterHourData]
}

/// Quarter hour data with order type breakdown
struct QuarterHourData: Codable {
    let qtrHrNum: Int
    let busHrNum: Int
    let dpName: String?
    let orderTypes: [QuarterHourOrderType]
}

/// Order type data within a quarter hour period
struct QuarterHourOrderType: Codable {
    let otNum: Int
    let ocNum: Int?
    let netSlsTtl: Double
    let transCnclTtl: Double?
    let transCnclCnt: Int?
    let chkOpnCnt: Int
    let chkClsdCnt: Int
    let prepCost: Double?
    let dscTtl: Double?
    let svcTtl: Double?
    let nonRevSvcTtl: Double?
    let taxColTtl: Double?
    let rtrnCnt: Int?
    let rtrnTtl: Double?
    let chkCnt: Int?
    let gstCnt: Int?
    let tblTurnCnt: Int?
    let dineTimeInMins: Int?
    let vdTtl: Double?
    let vdCnt: Int?
    let errCorTtl: Double?
    let errCorCnt: Int?
    let mngrVdTtl: Double?
    let mngrVdCnt: Int?
}

// MARK: - Array Extension (reuse existing chunking logic from SalesDataService)