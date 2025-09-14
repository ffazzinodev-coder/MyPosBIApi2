import Foundation
import Supabase

/// Service for managing daily order type cache in Supabase
@MainActor
class OrderTypeCacheService: ObservableObject {
    private let supabase: SupabaseClient
    
    init(supabase: SupabaseClient) {
        self.supabase = supabase
    }
    
    /// Clear all cached order type data for an organization (ONLY for manual refresh)
    func clearAllCachedOrderTypes(orgIdentifier: String, configurationId: UUID, isManualRefresh: Bool = false) async -> Bool {
        guard isManualRefresh else {
            print("🛡️ [CACHE_PRESERVE] Automatic clear blocked - use isManualRefresh: true for intentional clearing")
            return true
        }
        
        do {
            try await supabase
                .from("order_types_daily_cache")
                .delete()
                .eq("org_identifier", value: orgIdentifier)
                .eq("configuration_id", value: configurationId)
                .execute()
            
            print("🗑️ All cached order type data cleared for organization: \(orgIdentifier), configuration: \(configurationId)")
            return true
        } catch {
            print("❌ Error clearing cached order types: \(error)")
            return false
        }
    }
    
    /// Clear cached order type data for multiple organizations (SAFE logout option) - DISABLED TO PRESERVE CACHE
    func clearCachedOrderTypesForOrganizations(orgIdentifiers: [String]) async -> Bool {
        guard !orgIdentifiers.isEmpty else {
            print("🗑️ No organizations specified, skipping order type cache clear")
            return true
        }
        
        // IMPORTANT: Cache preservation for logout - DO NOT DELETE SUPABASE RECORDS
        print("🛡️ [CACHE_PRESERVE] Logout detected - preserving all order type cache data for organizations: \(orgIdentifiers)")
        print("🛡️ [CACHE_PRESERVE] Order type cache records are expensive Oracle API calls - keeping them for future sessions")
        
        // Return success without actually clearing cache
        return true
    }
    
    /// Get cached order type data for a specific date and configuration
    func getCachedOrderTypes(orgIdentifier: String, configurationId: UUID, date: Date) async -> [OrderTypeDailyCache] {
        do {
            let response: [OrderTypeDailyCache] = try await supabase
                .from("order_types_daily_cache")
                .select()
                .eq("org_identifier", value: orgIdentifier)
                .eq("configuration_id", value: configurationId)
                .eq("business_date", value: date)
                .execute()
                .value
            
            return response
        } catch {
            print("❌ Error fetching cached order types: \(error)")
            return []
        }
    }
    
    /// Save order type data with API response in JSONB format
    func saveOrderTypeDataBatch(
        orgIdentifier: String,
        configurationId: UUID,
        date: Date,
        apiResponse: [String: Any]
    ) async -> OrderTypeDailyCache? {
        do {
            print("🔄 [ORDER_TYPE_CACHE] Starting JSONB save for org: \(orgIdentifier), config: \(configurationId), date: \(date)")
            
            // Create cache entry with API response and current timestamp
            let cacheEntry = OrderTypeDailyCache(
                orgIdentifier: orgIdentifier,
                businessDate: date,
                configurationId: configurationId,
                apiResponse: apiResponse,
                createdAt: Date(), // Will be ignored if record exists
                updatedAt: Date()  // Force current timestamp
            )
            
            // Save single record with JSONB data and return the saved record
            let savedRecords: [OrderTypeDailyCache] = try await supabase
                .from("order_types_daily_cache")
                .upsert(cacheEntry, onConflict: "org_identifier,business_date,configuration_id")
                .select()
                .execute()
                .value
            
            print("✅ [ORDER_TYPE_CACHE] Successfully saved JSONB data for \(orgIdentifier)/\(configurationId)/\(date)")
            return savedRecords.first
            
        } catch {
            print("❌ [ORDER_TYPE_CACHE] Failed to save JSONB data: \(error)")
            print("❌ [ORDER_TYPE_CACHE] Error details: \(error.localizedDescription)")
            print("❌ [ORDER_TYPE_CACHE] Error type: \(type(of: error))")
            return nil
        }
    }
    
    /// Delete order type data for a specific organization and date (ONLY for manual refresh)
    func deleteOrderTypesByDate(orgIdentifier: String, configurationId: UUID, date: Date, isManualRefresh: Bool = false) async -> Bool {
        guard isManualRefresh else {
            print("🛡️ [CACHE_PRESERVE] Automatic delete blocked - use isManualRefresh: true for intentional deletion")
            return true
        }
        
        do {
            try await supabase
                .from("order_types_daily_cache")
                .delete()
                .eq("org_identifier", value: orgIdentifier)
                .eq("configuration_id", value: configurationId)
                .eq("business_date", value: date)
                .execute()
            
            print("🗑️ Order type data deleted successfully")
            return true
        } catch {
            print("❌ Error deleting order type data: \(error)")
            return false
        }
    }
    
    /// Check if order type data exists for a specific date
    func hasOrderTypeData(orgIdentifier: String, configurationId: UUID, date: Date) async -> Bool {
        do {
            let response: [OrderTypeDailyCache] = try await supabase
                .from("order_types_daily_cache")
                .select("id")
                .eq("org_identifier", value: orgIdentifier)
                .eq("configuration_id", value: configurationId)
                .eq("business_date", value: date)
                .limit(1)
                .execute()
                .value
            
            return !response.isEmpty
        } catch {
            print("❌ Error checking order type data existence: \(error)")
            return false
        }
    }
    
    /// Get order type data with smart cache logic (similar to sales cache)
    func getOrderTypeDataWithCacheCheck(orgIdentifier: String, configurationId: UUID, date: Date) async -> (data: [OrderTypeDailyCache], needsRefresh: Bool) {
        let cachedData = await getCachedOrderTypes(orgIdentifier: orgIdentifier, configurationId: configurationId, date: date)
        
        guard !cachedData.isEmpty else {
            print("📊 [ORDER_TYPE_CACHE_CHECK] No cache found for \(date)")
            return (data: [], needsRefresh: true)
        }
        
        // Smart cache logic: Check if updated_at is older than business_date
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let businessDate = calendar.startOfDay(for: date)
        
        for cache in cachedData {
            let updatedAt = cache.updatedAt
            
            // If this is today or future date, always allow refresh
            if businessDate >= today {
                print("📊 [ORDER_TYPE_CACHE_CHECK] Today/Future date - cache can be refreshed")
                continue
            }
            
            // For past dates, check if cache is stale
            if updatedAt < businessDate {
                print("📊 [ORDER_TYPE_CACHE_CHECK] ⚠️ Stale cache for \(date): updated_at (\(updatedAt)) < business_date (\(businessDate))")
                return (data: cachedData, needsRefresh: true)
            }
        }
        
        print("📊 [ORDER_TYPE_CACHE_CHECK] ✅ Fresh cache found for \(date)")
        return (data: cachedData, needsRefresh: false)
    }
}