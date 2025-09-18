import Foundation
import Supabase

/// Service for managing quarter hour totals cache in Supabase
/// Follows the same patterns as SalesCacheService for consistency
@MainActor
class QuarterHourCacheService: ObservableObject {
    private let supabase: SupabaseClient
    
    init(supabase: SupabaseClient) {
        self.supabase = supabase
    }
    
    // MARK: - Save Operations
    
    /// Save quarter hour totals data to cache
    func saveQuarterHourTotals(
        orgIdentifier: String,
        configurationId: UUID,
        locRef: String,
        date: Date,
        response: QuarterHourTotalsResponse
    ) async -> Bool {
        
        do {
            let dateFormatter = DateFormatter()
            dateFormatter.dateFormat = "yyyy-MM-dd"
            let dateString = dateFormatter.string(from: date)
            
            print("💾 [QH_CACHE] Saving quarter hour data for \(orgIdentifier)/\(locRef)/\(dateString)")
            
            // Convert response to dictionary for JSONB storage
            let encoder = JSONEncoder()
            let responseData = try encoder.encode(response)
            let responseDict = try JSONSerialization.jsonObject(with: responseData) as? [String: Any] ?? [:]
            
            // Create cache entry using the model (similar to SalesCacheService approach)
            let cacheEntry = QuarterHourCacheRecord(
                orgIdentifier: orgIdentifier,
                configurationId: configurationId,
                businessDate: dateString,
                locRef: locRef,
                apiResponse: responseDict,
                createdAt: Date(),
                updatedAt: Date()
            )
            
            // Use upsert with the model (following SalesCacheService pattern)
            let savedRecords: [QuarterHourCacheRecord] = try await supabase
                .from("quarter_hour_cache_by_locref")
                .upsert(cacheEntry, onConflict: "org_identifier,configuration_id,business_date,loc_ref")
                .select()
                .execute()
                .value
            
            print("💾 [QH_CACHE] ✅ Saved quarter hour cache record")
            
            if savedRecords.isEmpty {
                print("⚠️ [QH_CACHE] Warning: No records returned from upsert operation")
            }
            
            return true
            
        } catch {
            print("❌ [QH_CACHE] Error saving quarter hour data: \(error)")
            return false
        }
    }
    
    // MARK: - Fetch Operations
    
    /// Get quarter hour data for a specific location and date
    func getQuarterHourData(
        orgIdentifier: String,
        configurationId: UUID,
        locRef: String,
        date: Date
    ) async -> QuarterHourTotalsResponse? {
        
        do {
            let dateFormatter = DateFormatter()
            dateFormatter.dateFormat = "yyyy-MM-dd"
            let dateString = dateFormatter.string(from: date)
            
            let records: [QuarterHourCacheRecord] = try await supabase
                .from("quarter_hour_cache_by_locref")
                .select()
                .eq("org_identifier", value: orgIdentifier)
                .eq("configuration_id", value: configurationId)
                .eq("business_date", value: dateString)
                .eq("loc_ref", value: locRef)
                .execute()
                .value
            
            guard let record = records.first,
                  let apiResponse = record.apiResponse else {
                print("💾 [QH_CACHE] No cached data found for \(locRef) on \(dateString)")
                return nil
            }
            
            // Convert JSONB back to QuarterHourTotalsResponse
            let responseData = try JSONSerialization.data(withJSONObject: apiResponse)
            let response = try JSONDecoder().decode(QuarterHourTotalsResponse.self, from: responseData)
            
            print("💾 [QH_CACHE] ✅ Retrieved cached quarter hour data for \(locRef)")
            return response
            
        } catch {
            print("❌ [QH_CACHE] Error fetching quarter hour data: \(error)")
            return nil
        }
    }
    
    /// Get quarter hour data for all locations on a specific date
    func getQuarterHourDataForAllLocations(
        orgIdentifier: String,
        configurationId: UUID,
        date: Date
    ) async -> [String: QuarterHourTotalsResponse] {
        
        do {
            let dateFormatter = DateFormatter()
            dateFormatter.dateFormat = "yyyy-MM-dd"
            let dateString = dateFormatter.string(from: date)
            
            let records: [QuarterHourCacheRecord] = try await supabase
                .from("quarter_hour_cache_by_locref")
                .select()
                .eq("org_identifier", value: orgIdentifier)
                .eq("configuration_id", value: configurationId)
                .eq("business_date", value: dateString)
                .execute()
                .value
            
            var results: [String: QuarterHourTotalsResponse] = [:]
            
            for record in records {
                guard let apiResponse = record.apiResponse else { continue }
                
                do {
                    let responseData = try JSONSerialization.data(withJSONObject: apiResponse)
                    let response = try JSONDecoder().decode(QuarterHourTotalsResponse.self, from: responseData)
                    results[record.locRef] = response
                } catch {
                    print("❌ [QH_CACHE] Error decoding cached data for \(record.locRef): \(error)")
                }
            }
            
            print("💾 [QH_CACHE] ✅ Retrieved \(results.count) quarter hour records for \(dateString)")
            return results
            
        } catch {
            print("❌ [QH_CACHE] Error fetching quarter hour data for all locations: \(error)")
            return [:]
        }
    }
    
    /// Get quarter hour data for a date range (for charts and analysis)
    func getQuarterHourDataRange(
        orgIdentifier: String,
        configurationId: UUID,
        startDate: Date,
        endDate: Date
    ) async -> [QuarterHourCacheRecord] {
        
        do {
            let dateFormatter = DateFormatter()
            dateFormatter.dateFormat = "yyyy-MM-dd"
            let startDateString = dateFormatter.string(from: startDate)
            let endDateString = dateFormatter.string(from: endDate)
            
            let records: [QuarterHourCacheRecord] = try await supabase
                .from("quarter_hour_cache_by_locref")
                .select()
                .eq("org_identifier", value: orgIdentifier)
                .eq("configuration_id", value: configurationId)
                .gte("business_date", value: startDateString)
                .lte("business_date", value: endDateString)
                .order("business_date", ascending: true)
                .order("loc_ref", ascending: true)
                .execute()
                .value
            
            print("💾 [QH_CACHE] ✅ Retrieved \(records.count) quarter hour records for range \(startDateString) - \(endDateString)")
            return records
            
        } catch {
            print("❌ [QH_CACHE] Error fetching quarter hour data range: \(error)")
            return []
        }
    }
    
    // MARK: - Maintenance Operations
    
    /// Clear quarter hour cache for a specific date
    func clearQuarterHourCache(
        orgIdentifier: String,
        configurationId: UUID,
        date: Date
    ) async -> Bool {
        
        do {
            let dateFormatter = DateFormatter()
            dateFormatter.dateFormat = "yyyy-MM-dd"
            let dateString = dateFormatter.string(from: date)
            
            try await supabase
                .from("quarter_hour_cache_by_locref")
                .delete()
                .eq("org_identifier", value: orgIdentifier)
                .eq("configuration_id", value: configurationId)
                .eq("business_date", value: dateString)
                .execute()
            
            print("🗑️ [QH_CACHE] ✅ Cleared quarter hour cache for \(dateString)")
            return true
            
        } catch {
            print("❌ [QH_CACHE] Error clearing quarter hour cache: \(error)")
            return false
        }
    }
    
    /// Clear all quarter hour cache for an organization (manual refresh only)
    func clearAllQuarterHourCache(
        orgIdentifier: String,
        configurationId: UUID,
        isManualRefresh: Bool = false
    ) async -> Bool {
        
        guard isManualRefresh else {
            print("🛡️ [QH_CACHE] Automatic clear blocked - use isManualRefresh: true for intentional clearing")
            return true
        }
        
        do {
            try await supabase
                .from("quarter_hour_cache_by_locref")
                .delete()
                .eq("org_identifier", value: orgIdentifier)
                .eq("configuration_id", value: configurationId)
                .execute()
            
            print("🗑️ [QH_CACHE] ✅ Cleared all quarter hour cache for org: \(orgIdentifier)")
            return true
            
        } catch {
            print("❌ [QH_CACHE] Error clearing all quarter hour cache: \(error)")
            return false
        }
    }
    
    /// Get cache statistics for monitoring
    func getCacheStatistics(
        orgIdentifier: String,
        configurationId: UUID,
        days: Int = 7
    ) async -> QuarterHourCacheStats {
        
        let endDate = Date()
        let startDate = Calendar.current.date(byAdding: .day, value: -days, to: endDate) ?? endDate
        
        let records = await getQuarterHourDataRange(
            orgIdentifier: orgIdentifier,
            configurationId: configurationId,
            startDate: startDate,
            endDate: endDate
        )
        
        let totalRecords = records.count
        let uniqueDates = Set(records.map { $0.businessDate }).count
        let uniqueLocations = Set(records.map { $0.locRef }).count
        let latestUpdate = records.compactMap { $0.updatedAt }.max()
        
        return QuarterHourCacheStats(
            totalRecords: totalRecords,
            uniqueDates: uniqueDates,
            uniqueLocations: uniqueLocations,
            dateRange: days,
            latestUpdate: latestUpdate
        )
    }
}

// MARK: - Data Models

/// Database record structure for quarter hour cache
struct QuarterHourCacheRecord: Codable {
    let id: UUID
    let orgIdentifier: String
    let configurationId: UUID
    let businessDate: String
    let locRef: String
    let apiResponse: [String: Any]?
    let createdAt: Date?
    let updatedAt: Date?
    
    enum CodingKeys: String, CodingKey {
        case id
        case orgIdentifier = "org_identifier"
        case configurationId = "configuration_id"
        case businessDate = "business_date"
        case locRef = "loc_ref"
        case apiResponse = "api_response"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
    
    init(id: UUID = UUID(), orgIdentifier: String, configurationId: UUID, businessDate: String, locRef: String, apiResponse: [String: Any]?, createdAt: Date?, updatedAt: Date?) {
        self.id = id
        self.orgIdentifier = orgIdentifier
        self.configurationId = configurationId
        self.businessDate = businessDate
        self.locRef = locRef
        self.apiResponse = apiResponse
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        
        id = try container.decode(UUID.self, forKey: .id)
        orgIdentifier = try container.decode(String.self, forKey: .orgIdentifier)
        configurationId = try container.decode(UUID.self, forKey: .configurationId)
        businessDate = try container.decode(String.self, forKey: .businessDate)
        locRef = try container.decode(String.self, forKey: .locRef)
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt)
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
        
        // Handle JSONB api_response using AnyCodable
        if let anyResponse = try container.decodeIfPresent(AnyCodable.self, forKey: .apiResponse) {
            if let responseDict = anyResponse.value as? [String: Any] {
                apiResponse = responseDict
            } else {
                apiResponse = nil
            }
        } else {
            apiResponse = nil
        }
    }
    
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        
        try container.encode(id, forKey: .id)
        try container.encode(orgIdentifier, forKey: .orgIdentifier)
        try container.encode(configurationId, forKey: .configurationId)
        try container.encode(businessDate, forKey: .businessDate)
        try container.encode(locRef, forKey: .locRef)
        try container.encodeIfPresent(createdAt, forKey: .createdAt)
        try container.encodeIfPresent(updatedAt, forKey: .updatedAt)
        // Handle JSONB api_response using AnyCodable
        if let response = apiResponse {
            try container.encode(AnyCodable(response), forKey: .apiResponse)
        }
    }
}

/// Statistics for quarter hour cache monitoring
struct QuarterHourCacheStats {
    let totalRecords: Int
    let uniqueDates: Int
    let uniqueLocations: Int
    let dateRange: Int
    let latestUpdate: Date?
    
    var averageRecordsPerDay: Double {
        guard uniqueDates > 0 else { return 0 }
        return Double(totalRecords) / Double(uniqueDates)
    }
    
    var averageRecordsPerLocation: Double {
        guard uniqueLocations > 0 else { return 0 }
        return Double(totalRecords) / Double(uniqueLocations)
    }
}

// MARK: - Helper Extensions

extension QuarterHourCacheService {
    
    /// Batch save multiple quarter hour responses (for bulk operations)
    func batchSaveQuarterHourTotals(
        orgIdentifier: String,
        configurationId: UUID,
        date: Date,
        responses: [String: QuarterHourTotalsResponse]
    ) async -> Bool {
        
        var successCount = 0
        let totalCount = responses.count
        
        print("💾 [QH_CACHE] Starting batch save of \(totalCount) quarter hour records")
        
        for (locRef, response) in responses {
            let success = await saveQuarterHourTotals(
                orgIdentifier: orgIdentifier,
                configurationId: configurationId,
                locRef: locRef,
                date: date,
                response: response
            )
            
            if success {
                successCount += 1
            }
        }
        
        let successRate = Double(successCount) / Double(totalCount)
        print("💾 [QH_CACHE] ✅ Batch save completed: \(successCount)/\(totalCount) (\(String(format: "%.1f", successRate * 100))%)")
        
        return successRate > 0.8 // Consider successful if >80% succeeded
    }
}