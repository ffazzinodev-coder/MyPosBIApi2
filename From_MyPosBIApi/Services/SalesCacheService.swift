import Foundation
import Supabase

/// Service for managing daily sales cache in Supabase
@MainActor
class SalesCacheService: ObservableObject {
    private let supabase: SupabaseClient
    
    // Public accessor for creating other cache services (e.g., QuarterHourCacheService)
    internal var supabaseClient: SupabaseClient {
        return supabase
    }
    
    init(supabase: SupabaseClient) {
        self.supabase = supabase
    }
    

    
    /// Clear all cached data for an organization (ONLY for manual refresh)
    func clearAllCachedSales(orgIdentifier: String, configurationId: UUID, isManualRefresh: Bool = false) async -> Bool {
        guard isManualRefresh else {
            print("🛡️ [CACHE_PRESERVE] Automatic clear blocked - use isManualRefresh: true for intentional clearing")
            return true
        }
        
        do {
            try await supabase
                .from("daily_sales_cache_bylocref")
                .delete()
                .eq("org_identifier", value: orgIdentifier)
                .eq("configuration_id", value: configurationId)
                .execute()
            
            print("🗑️ All cached sales data cleared for organization: \(orgIdentifier), configuration: \(configurationId)")
            return true
        } catch {
            print("❌ Error clearing cached sales: \(error)")
            return false
        }
    }
    
    /// Clear cached data for multiple organizations (SAFE logout option) - DISABLED TO PRESERVE CACHE
    func clearCachedSalesForOrganizations(orgIdentifiers: [String]) async -> Bool {
        guard !orgIdentifiers.isEmpty else {
            print("🗑️ No organizations specified, skipping cache clear")
            return true
        }
        
        // IMPORTANT: Cache preservation for logout - DO NOT DELETE SUPABASE RECORDS
        print("🛡️ [CACHE_PRESERVE] Logout detected - preserving all cache data for organizations: \(orgIdentifiers)")
        print("🛡️ [CACHE_PRESERVE] Cache records are expensive Oracle API calls - keeping them for future sessions")
        
        // Return success without actually clearing cache
        return true
    }
    
    /// Get cached data for the last N days
    func getRecentCachedSales(orgIdentifier: String, configurationId: UUID, days: Int = 7) async -> [DailySalesCacheByLocRef] {
        do {
            let calendar = Calendar.current
            let startDate = calendar.date(byAdding: .day, value: -days, to: Date()) ?? Date()
            
            // Convert date to simple date format (yyyy-MM-dd) for query
            let dateFormatter = DateFormatter()
            dateFormatter.dateFormat = "yyyy-MM-dd"
            dateFormatter.timeZone = TimeZone.current
            let startDateString = dateFormatter.string(from: startDate)
            
            let response: [DailySalesCacheByLocRef] = try await supabase
                .from("daily_sales_cache_bylocref")
                .select()
                .eq("org_identifier", value: orgIdentifier)
                .eq("configuration_id", value: configurationId)
                .gte("business_date", value: startDateString)
                .order("business_date", ascending: false)
                .execute()
                .value
            
            return response
        } catch {
            print("❌ Error fetching recent cached sales: \(error)")
            return []
        }
    }
    
    /// Get cached data for N days before a specific end date (OPTIMIZED for chart loading)
    func getSalesDataRange(orgIdentifier: String, configurationId: UUID, endDate: Date, days: Int = 7) async -> [DailySalesCacheByLocRef] {
        do {
            let calendar = Calendar.current
            // Calculate start date: N days before the end date
            let startDate = calendar.date(byAdding: .day, value: -(days - 1), to: endDate) ?? endDate
            
            // Convert dates to simple date format (yyyy-MM-dd) for query
            let dateFormatter = DateFormatter()
            dateFormatter.dateFormat = "yyyy-MM-dd"
            dateFormatter.timeZone = TimeZone.current
            let startDateString = dateFormatter.string(from: startDate)
            let endDateString = dateFormatter.string(from: endDate)
            
            print("🚀 [CACHE_OPTIMIZED] Fetching sales data range: \(startDateString) to \(endDateString)")
            
            let response: [DailySalesCacheByLocRef] = try await supabase
                .from("daily_sales_cache_bylocref")
                .select()
                .eq("org_identifier", value: orgIdentifier)
                .eq("configuration_id", value: configurationId)
                .gte("business_date", value: startDateString)
                .lte("business_date", value: endDateString)
                .order("business_date", ascending: true)
                .execute()
                .value
            
            print("🚀 [CACHE_OPTIMIZED] Retrieved \(response.count) records in date range with single query")
            return response
        } catch {
            print("❌ Error fetching sales data range: \(error)")
            return []
        }
    }
    
    // MARK: - New Methods for Detailed Location Data
    
    /// Save sales data with API response in JSONB format
    func saveSalesDataBatch(
        orgIdentifier: String,
        configurationId: UUID,
        date: Date,
        apiResponse: [String: Any],
        isPartialUpdate: Bool = false
    ) async -> DailySalesCacheByLocRef? {
        do {
            print("🔄 [CACHE] Starting JSONB save for org: \(orgIdentifier), config: \(configurationId), date: \(date)")
            if isPartialUpdate {
                print("🔄 [CACHE] ⚡ Partial update mode - merging with existing data")
            }
            
            var finalApiResponse = apiResponse
            
            // If this is a partial update, merge with existing data
            if isPartialUpdate {
                let existingData = await getSalesByLocRef(
                    orgIdentifier: orgIdentifier,
                    configurationId: configurationId,
                    date: date
                )
                
                if let existingRecord = existingData.first {
                    print("🔄 [CACHE] Found existing record, merging data")
                    finalApiResponse = mergeApiResponses(
                        existing: existingRecord.apiResponse,
                        new: apiResponse
                    )
                    print("🔄 [CACHE] Merge completed")
                } else {
                    print("🔄 [CACHE] No existing record found, using new data as-is")
                }
            }
            
            // Create cache entry with merged API response and current timestamp
            let cacheEntry = DailySalesCacheByLocRef(
                orgIdentifier: orgIdentifier,
                businessDate: date,
                configurationId: configurationId,
                apiResponse: finalApiResponse,
                createdAt: Date(), // Will be ignored if record exists
                updatedAt: Date()  // Force current timestamp
            )
            
            // Save single record with JSONB data and return the saved record
            let savedRecords: [DailySalesCacheByLocRef] = try await supabase
                .from("daily_sales_cache_bylocref")
                .upsert(cacheEntry, onConflict: "org_identifier,business_date,configuration_id")
                .select()
                .execute()
                .value
            
            let updateType = isPartialUpdate ? "merged" : "full"
            print("✅ [CACHE] Successfully saved \(updateType) JSONB data for \(orgIdentifier)/\(configurationId)/\(date)")
            return savedRecords.first
            
        } catch {
            print("❌ [CACHE] Failed to save JSONB data: \(error)")
            print("❌ [CACHE] Error details: \(error.localizedDescription)")
            print("❌ [CACHE] Error type: \(type(of: error))")
            return nil
        }
    }
    
    /// Merge two API responses, updating locations in existing with data from new
    private func mergeApiResponses(existing: [String: Any], new: [String: Any]) -> [String: Any] {
        var merged = existing
        
        // Get the locationData arrays from both responses
        guard let newLocationData = new["locationData"] as? [[String: Any]] else {
            print("⚠️ [CACHE_MERGE] No locationData in new response")
            return existing
        }
        
        var existingLocationData = (existing["locationData"] as? [[String: Any]]) ?? []
        
        // For each location in the new data, update or add it to existing data
        for newLocation in newLocationData {
            guard let newLocRef = newLocation["locRef"] as? String else { continue }
            
            // Find if this location already exists in the existing data
            if let existingIndex = existingLocationData.firstIndex(where: { 
                ($0["locRef"] as? String) == newLocRef 
            }) {
                // Update existing location
                existingLocationData[existingIndex] = newLocation
                print("🔄 [CACHE_MERGE] Updated location \(newLocRef)")
            } else {
                // Add new location
                existingLocationData.append(newLocation)
                print("🔄 [CACHE_MERGE] Added new location \(newLocRef)")
            }
        }
        
        // Update the merged response with the updated locationData
        merged["locationData"] = existingLocationData
        
        // Update other top-level fields from new response if they exist
        if new["totalSales"] != nil {
            // For partial updates, we need to recalculate totals from merged location data
            let recalculatedTotalSales = existingLocationData.reduce(0.0) { sum, location in
                return sum + ((location["sales"] as? Double) ?? 0.0)
            }
            merged["totalSales"] = recalculatedTotalSales
        }
        
        if new["locationCount"] != nil {
            merged["locationCount"] = existingLocationData.count
        }
        
        print("🔄 [CACHE_MERGE] Merge completed with \(existingLocationData.count) total locations")
        return merged
    }
    
    /// Get detailed sales data by location for a specific date (JSONB version)
    func getSalesByLocRef(orgIdentifier: String, configurationId: UUID, date: Date) async -> [DailySalesCacheByLocRef] {
        do {
            let response: [DailySalesCacheByLocRef] = try await supabase
                .from("daily_sales_cache_bylocref")
                .select()
                .eq("org_identifier", value: orgIdentifier)
                .eq("configuration_id", value: configurationId)
                .eq("business_date", value: date)
                .execute()
                .value
            
            return response
        } catch {
            print("❌ Error fetching sales by location: \(error)")
            return []
        }
    }
    
    /// Get daily sales total calculated from detailed data
    /// TODO: Implement when Supabase function is ready
    func getDailySalesTotal(configurationId: UUID, date: Date) async -> DailySalesData? {
        // For now, return nil - this will be implemented when the Supabase function is ready
        print("⚠️ getDailySalesTotal not yet implemented")
        return nil
    }
    
    /// Delete detailed location data for a specific organization and date (ONLY for manual refresh)
    func deleteSalesByLocRef(orgIdentifier: String, configurationId: UUID, date: Date, isManualRefresh: Bool = false) async -> Bool {
        guard isManualRefresh else {
            print("🛡️ [CACHE_PRESERVE] Automatic delete blocked - use isManualRefresh: true for intentional deletion")
            return true
        }
        
        do {
            try await supabase
                .from("daily_sales_cache_bylocref")
                .delete()
                .eq("org_identifier", value: orgIdentifier)
                .eq("configuration_id", value: configurationId)
                .eq("business_date", value: date)
                .execute()
            
            print("🗑️ Detailed location sales data deleted successfully")
            return true
        } catch {
            print("❌ Error deleting detailed location sales: \(error)")
            return false
        }
    }
}
