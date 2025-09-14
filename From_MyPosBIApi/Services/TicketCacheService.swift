import Foundation
import Supabase
import SwiftUI

// MARK: - Cache Models

struct GuestChecksCacheEntry: Codable, Identifiable {
    let id: String
    let orgIdentifier: String
    let locRef: String
    let busDt: String
    let curUtc: String           // Cambiato da Date a String
    let guestChecks: [GuestCheck]
    let updatedAt: String        // Cambiato da Date a String
    let configurationId: String? // Nuovo campo per associare alla configurazione
    
    init(orgIdentifier: String, locRef: String, busDt: String, curUtc: String, guestChecks: [GuestCheck], updatedAt: String, configurationId: String? = nil) {
        self.id = "\(orgIdentifier)_\(locRef)_\(busDt)_\(configurationId ?? "null")"
        self.orgIdentifier = orgIdentifier
        self.locRef = locRef
        self.busDt = busDt
        self.curUtc = curUtc
        self.guestChecks = guestChecks
        self.updatedAt = updatedAt
        self.configurationId = configurationId
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.orgIdentifier = try container.decode(String.self, forKey: .orgIdentifier)
        self.locRef = try container.decode(String.self, forKey: .locRef)
        self.busDt = try container.decode(String.self, forKey: .busDt)
        self.curUtc = try container.decode(String.self, forKey: .curUtc)
        self.guestChecks = try container.decode([GuestCheck].self, forKey: .guestChecks)
        self.updatedAt = try container.decode(String.self, forKey: .updatedAt)
        self.configurationId = try container.decodeIfPresent(String.self, forKey: .configurationId)
        self.id = "\(orgIdentifier)_\(locRef)_\(busDt)_\(configurationId ?? "null")"
    }
    
    enum CodingKeys: String, CodingKey {
        case orgIdentifier = "org_identifier"
        case locRef = "loc_ref"
        case busDt = "bus_dt"
        case curUtc = "cur_utc"
        case guestChecks = "guest_checks"
        case updatedAt = "updated_at"
        case configurationId = "configuration_id"
    }
}

@MainActor
class TicketCacheService: ObservableObject {
    private let supabase: SupabaseClient
    private var localCache: LocalTicketCacheService?
    
    // Flag temporaneo per disabilitare la cache locale
    private let disableLocalCache = true
    
    init() {
        self.supabase = SupabaseConfig.createClient()
        self.localCache = disableLocalCache ? nil : LocalTicketCacheService()
    }
    
    // MARK: - Cache Operations
    
    /// Salva i ticket in cache per una specifica combinazione (org, locRef, busDt)
    func saveGuestChecks(
        orgIdentifier: String,
        locRef: String,
        busDt: Date,
        curUTC: String,
        guestChecks: [GuestCheck],
        configurationId: String? = nil
    ) async throws {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let busDtString = dateFormatter.string(from: busDt)
        
        // Converti curUTC dall'API in formato timestamp Supabase
        let apiFormatter = DateFormatter()
        apiFormatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        apiFormatter.timeZone = TimeZone(abbreviation: "UTC")
        
        let supabaseFormatter = DateFormatter()
        supabaseFormatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss+00:00"
        supabaseFormatter.timeZone = TimeZone(abbreviation: "UTC")
        
        // Converti curUTC da API format a Supabase format
        var curUTCForSupabase: String
        if let date = apiFormatter.date(from: curUTC) {
            curUTCForSupabase = supabaseFormatter.string(from: date)
        } else {
            // Fallback: aggiungi timezone se mancante
            curUTCForSupabase = curUTC + "+00:00"
        }
        
        // Prepara updated_at
        let currentTimestamp = Date()
        let updatedAtString = supabaseFormatter.string(from: currentTimestamp)
        
        // Crea l'entry per la cache
        let cacheEntry = GuestChecksCacheEntry(
            orgIdentifier: orgIdentifier,
            locRef: locRef,
            busDt: busDtString,
            curUtc: curUTCForSupabase,
            guestChecks: guestChecks,
            updatedAt: updatedAtString,
            configurationId: configurationId
        )
        
        // Delete existing entry first, then insert new one
        var deleteQuery = supabase
            .from("daily_sales_cache_getguestchecks")
            .delete()
            .eq("org_identifier", value: orgIdentifier)
            .eq("loc_ref", value: locRef)
            .eq("bus_dt", value: busDtString)
        
        // CRITICAL: Include configuration_id to avoid deleting entries from other configurations
        if let configurationId = configurationId {
            deleteQuery = deleteQuery.eq("configuration_id", value: configurationId)
        } else {
            // Se configuration_id è nil, cancella solo entry senza configuration_id
            deleteQuery = deleteQuery.is("configuration_id", value: nil)
        }
        
        try await deleteQuery.execute()
        
        // Insert new entry
        try await supabase
            .from("daily_sales_cache_getguestchecks")
            .insert(cacheEntry)
            .execute()
        

    }
    
    /// Recupera i ticket dalla cache per una specifica combinazione
    func getGuestChecksFromCache(
        orgIdentifier: String,
        locRef: String,
        busDt: Date,
        configurationId: String? = nil
    ) async -> (curUTC: String?, guestChecks: [GuestCheck])? {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let busDtString = dateFormatter.string(from: busDt)
        
        do {
            var query = supabase
                .from("daily_sales_cache_getguestchecks")
                .select()
                .eq("org_identifier", value: orgIdentifier)
                .eq("loc_ref", value: locRef)
                .eq("bus_dt", value: busDtString)
            
            // Filtra per configuration_id se fornito
            if let configurationId = configurationId {
                query = query.eq("configuration_id", value: configurationId)
            } else {
                // Se configuration_id è nil, cerca solo entry senza configuration_id
                query = query.is("configuration_id", value: nil)
            }
            
            let response = try await query.execute()
            
            // Verifica se ci sono risultati
            guard let jsonArray = try JSONSerialization.jsonObject(with: response.data) as? [[String: Any]],
                  !jsonArray.isEmpty else {
                return nil
            }
            
            // Prendi il primo (e unico) record
            let firstRecord = jsonArray[0]
            let recordData = try JSONSerialization.data(withJSONObject: firstRecord)
            let cacheEntry = try JSONDecoder().decode(GuestChecksCacheEntry.self, from: recordData)
            
            // Converti curUTC da formato Supabase a formato API
            let supabaseFormatter = DateFormatter()
            supabaseFormatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss+00:00"
            supabaseFormatter.timeZone = TimeZone(abbreviation: "UTC")
            
            let apiFormatter = DateFormatter()
            apiFormatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
            apiFormatter.timeZone = TimeZone(abbreviation: "UTC")
            
            var curUTCForAPI: String
            if let date = supabaseFormatter.date(from: cacheEntry.curUtc) {
                curUTCForAPI = apiFormatter.string(from: date)
            } else {
                // Fallback: rimuovi timezone se presente
                curUTCForAPI = cacheEntry.curUtc.replacingOccurrences(of: "+00:00", with: "")
            }
            
            return (curUTC: curUTCForAPI, guestChecks: cacheEntry.guestChecks)
            
        } catch {
            // Silently handle cache read error
        }
        
        return nil
    }
    
    /// Recupera i ticket dalla cache per TUTTE le location con una singola query (OTTIMIZZATA)
    func getGuestChecksForAllLocations(
        orgIdentifier: String,
        locRefs: [String],
        busDt: Date,
        configurationId: String? = nil
    ) async -> [String: [GuestCheck]] {
        guard !locRefs.isEmpty else { return [:] }
        
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let busDtString = dateFormatter.string(from: busDt)
        
        do {
            print("🚀 [OPTIMIZED] Single query for \(locRefs.count) locations")
            let startTime = CFAbsoluteTimeGetCurrent()
            
            // SINGOLA QUERY per tutte le location
            var query = supabase
                .from("daily_sales_cache_getguestchecks")
                .select()
                .eq("org_identifier", value: orgIdentifier)
                .eq("bus_dt", value: busDtString)
                .in("loc_ref", values: locRefs)
            
            // Filtra per configuration_id se fornito
            if let configurationId = configurationId {
                query = query.eq("configuration_id", value: configurationId)
            } else {
                // Se configuration_id è nil, cerca solo entry senza configuration_id
                query = query.is("configuration_id", value: nil)
            }
            
            let response: [GuestChecksCacheEntry] = try await query
                .execute()
                .value
            
            let queryTime = CFAbsoluteTimeGetCurrent() - startTime
            print("🚀 [OPTIMIZED] Query completed in \(String(format: "%.2f", queryTime))s, found \(response.count) cache entries")
            
            // Raggruppa i risultati per locRef
            var resultsByLocRef: [String: [GuestCheck]] = [:]
            
            for cacheEntry in response {
                resultsByLocRef[cacheEntry.locRef] = cacheEntry.guestChecks
            }
            
            print("🚀 [OPTIMIZED] Processed \(resultsByLocRef.keys.count) locations with guest checks")
            return resultsByLocRef
            
        } catch {
            print("❌ [OPTIMIZED] Failed to load guest checks for multiple locations: \(error.localizedDescription)")
            return [:]
        }
    }
    
    /// Elimina la cache per una specifica combinazione
    func deleteGuestChecksCache(
        orgIdentifier: String,
        locRef: String,
        busDt: Date,
        configurationId: String? = nil
    ) async throws {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let busDtString = dateFormatter.string(from: busDt)
        
        var query = supabase
            .from("daily_sales_cache_getguestchecks")
            .delete()
            .eq("org_identifier", value: orgIdentifier)
            .eq("loc_ref", value: locRef)
            .eq("bus_dt", value: busDtString)
        
        // Filtra per configuration_id se fornito
        if let configurationId = configurationId {
            query = query.eq("configuration_id", value: configurationId)
        } else {
            // Se configuration_id è nil, cancella solo entry senza configuration_id
            query = query.is("configuration_id", value: nil)
        }
        
        try await query.execute()
        

    }
    
    /// Elimina tutta la cache per un'organizzazione (ONLY for manual refresh)
    func deleteAllCacheForOrganization(_ orgIdentifier: String, isManualRefresh: Bool = false) async throws {
        guard isManualRefresh else {
            print("🛡️ [CACHE_PRESERVE] Automatic delete blocked - use isManualRefresh: true for intentional clearing")
            return
        }
        
        try await supabase
            .from("daily_sales_cache_getguestchecks")
            .delete()
            .eq("org_identifier", value: orgIdentifier)
            .execute()
        
        print("🗑️ All ticket cache data cleared for organization: \(orgIdentifier)")
    }
    
    /// Batch read curUTC values for multiple locations (OPTIMIZED for Sync All)
    func getBatchCurUTCForLocations(
        orgIdentifier: String,
        locRefs: [String],
        busDt: Date,
        configurationId: String? = nil
    ) async -> [String: String] {
        guard !locRefs.isEmpty else { return [:] }
        
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let busDtString = dateFormatter.string(from: busDt)
        
        do {
            print("🚀 [BATCH_curUTC] Single query for \(locRefs.count) locations")
            let startTime = CFAbsoluteTimeGetCurrent()
            
            // SINGLE QUERY to get curUTC for all locations in batch
            var query = supabase
                .from("daily_sales_cache_getguestchecks")
                .select("loc_ref, cur_utc")
                .eq("org_identifier", value: orgIdentifier)
                .eq("bus_dt", value: busDtString)
                .in("loc_ref", values: locRefs)
            
            // Filtra per configuration_id se fornito
            if let configurationId = configurationId {
                query = query.eq("configuration_id", value: configurationId)
            } else {
                // Se configuration_id è nil, cerca solo entry senza configuration_id
                query = query.is("configuration_id", value: nil)
            }
            
            let response = try await query.execute()
            
            let queryTime = CFAbsoluteTimeGetCurrent() - startTime
            print("🚀 [BATCH_curUTC] Query completed in \(String(format: "%.3f", queryTime))s")
            
            // Parse response manually since we're selecting specific fields
            guard let jsonArray = try JSONSerialization.jsonObject(with: response.data) as? [[String: Any]] else {
                return [:]
            }
            
            var curUTCMap: [String: String] = [:]
            for record in jsonArray {
                if let locRef = record["loc_ref"] as? String,
                   let curUTC = record["cur_utc"] as? String {
                    // Convert from Supabase format to API format
                    let supabaseFormatter = DateFormatter()
                    supabaseFormatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss+00:00"
                    supabaseFormatter.timeZone = TimeZone(abbreviation: "UTC")
                    
                    let apiFormatter = DateFormatter()
                    apiFormatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
                    apiFormatter.timeZone = TimeZone(abbreviation: "UTC")
                    
                    if let date = supabaseFormatter.date(from: curUTC) {
                        curUTCMap[locRef] = apiFormatter.string(from: date)
                    } else {
                        // Fallback: remove timezone if present
                        curUTCMap[locRef] = curUTC.replacingOccurrences(of: "+00:00", with: "")
                    }
                }
            }
            
            print("🚀 [BATCH_curUTC] Found curUTC for \(curUTCMap.keys.count)/\(locRefs.count) locations")
            return curUTCMap
            
        } catch {
            print("❌ [BATCH_curUTC] Failed to batch read curUTC: \(error.localizedDescription)")
            return [:]
        }
    }
    
    /// Batch save multiple guest checks for different locations (OPTIMIZED for Sync All)
    func batchSaveGuestChecks(
        orgIdentifier: String,
        locationUpdates: [(locRef: String, busDt: Date, curUTC: String, guestChecks: [GuestCheck])],
        configurationId: String? = nil
    ) async throws {
        guard !locationUpdates.isEmpty else { return }
        
        print("🚀 [BATCH_SAVE] Preparing batch save for \(locationUpdates.count) locations")
        let startTime = CFAbsoluteTimeGetCurrent()
        
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        
        let supabaseFormatter = DateFormatter()
        supabaseFormatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss+00:00"
        supabaseFormatter.timeZone = TimeZone(abbreviation: "UTC")
        
        // Convert all updates to cache entries
        var cacheEntries: [GuestChecksCacheEntry] = []
        var deleteConditions: [(orgId: String, locRef: String, busDt: String, configurationId: String?)] = []
        
        for update in locationUpdates {
            let busDtString = dateFormatter.string(from: update.busDt)
            
            // Prepare for deletion
            deleteConditions.append((
                orgId: orgIdentifier,
                locRef: update.locRef,
                busDt: busDtString,
                configurationId: configurationId
            ))
            
            // Convert curUTC from API format to Supabase format
            let apiFormatter = DateFormatter()
            apiFormatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
            apiFormatter.timeZone = TimeZone(abbreviation: "UTC")
            
            var curUTCForSupabase: String
            if let date = apiFormatter.date(from: update.curUTC) {
                curUTCForSupabase = supabaseFormatter.string(from: date)
            } else {
                curUTCForSupabase = update.curUTC + "+00:00"
            }
            
            // Create cache entry
            let updatedAtString = supabaseFormatter.string(from: Date())
            let cacheEntry = GuestChecksCacheEntry(
                orgIdentifier: orgIdentifier,
                locRef: update.locRef,
                busDt: busDtString,
                curUtc: curUTCForSupabase,
                guestChecks: update.guestChecks,
                updatedAt: updatedAtString,
                configurationId: configurationId
            )
            cacheEntries.append(cacheEntry)
        }
        
        // 🎯 SUPABASE OPTIMIZED BATCH SIZE: 100 records per operation (hardcoded)
        let supabaseBatchSize = 100
        print("🚀 [BATCH_SAVE] Using Supabase batch size: \(supabaseBatchSize)")
        
        // Batch delete existing entries in chunks
        print("🚀 [BATCH_SAVE] Deleting existing entries in chunks of \(supabaseBatchSize)...")
        let deleteStartTime = CFAbsoluteTimeGetCurrent()
        
        for deleteChunk in deleteConditions.chunked(into: supabaseBatchSize) {
            // Delete in parallel within the chunk
            await withTaskGroup(of: Void.self) { group in
                for condition in deleteChunk {
                    group.addTask {
                        do {
                            var deleteQuery = self.supabase
                                .from("daily_sales_cache_getguestchecks")
                                .delete()
                                .eq("org_identifier", value: condition.orgId)
                                .eq("loc_ref", value: condition.locRef)
                                .eq("bus_dt", value: condition.busDt)
                            
                            // CRITICAL: Include configuration_id to avoid deleting entries from other configurations
                            if let configurationId = condition.configurationId {
                                deleteQuery = deleteQuery.eq("configuration_id", value: configurationId)
                            } else {
                                deleteQuery = deleteQuery.is("configuration_id", value: nil)
                            }
                            
                            try await deleteQuery.execute()
                        } catch {
                            print("⚠️ [BATCH_SAVE] Delete failed for \(condition.locRef): \(error.localizedDescription)")
                        }
                    }
                }
            }
        }
        
        let deleteTime = CFAbsoluteTimeGetCurrent() - deleteStartTime
        print("🚀 [BATCH_SAVE] Delete phase completed in \(String(format: "%.3f", deleteTime))s")
        
        // Batch insert new entries in chunks  
        print("🚀 [BATCH_SAVE] Inserting \(cacheEntries.count) entries in chunks of \(supabaseBatchSize)...")
        let insertStartTime = CFAbsoluteTimeGetCurrent()
        
        for (chunkIndex, insertChunk) in cacheEntries.chunked(into: supabaseBatchSize).enumerated() {
            print("🚀 [BATCH_SAVE] Processing insert chunk \(chunkIndex + 1) with \(insertChunk.count) entries")
            do {
                try await supabase
                    .from("daily_sales_cache_getguestchecks")
                    .insert(insertChunk)
                    .execute()
                print("🚀 [BATCH_SAVE] ✅ Chunk \(chunkIndex + 1) inserted successfully")
            } catch {
                print("⚠️ [BATCH_SAVE] ❌ Insert failed for chunk \(chunkIndex + 1): \(error.localizedDescription)")
                throw error
            }
        }
        
        let insertTime = CFAbsoluteTimeGetCurrent() - insertStartTime
        print("🚀 [BATCH_SAVE] Insert phase completed in \(String(format: "%.3f", insertTime))s")
        
        let totalTime = CFAbsoluteTimeGetCurrent() - startTime
        print("🚀 [BATCH_SAVE] Completed in \(String(format: "%.3f", totalTime))s")
    }
    
    /// Elimina tutta la cache per tutti gli utenti (nuclear option per logout)
    func clearAllCache() async {
        print("🧹 [CACHE_SERVICE] Clearing all cache for all users")
        do {
            try await supabase
                .from("daily_sales_cache_getguestchecks")
                .delete()
                .gte("created_at", value: "1900-01-01") // Delete all records (using date filter)
                .execute()
            
            print("🧹 [CACHE_SERVICE] ✅ All cache cleared successfully")
        } catch {
            print("🧹 [CACHE_SERVICE] ⚠️ Error clearing cache: \(error.localizedDescription)")
        }
    }
    
    /// Clear cache for specific user/organization (SAFE logout option) - DISABLED TO PRESERVE CACHE
    func clearCacheForUser(userId: String, orgIdentifiers: [String]) async {
        print("🧹 [CACHE_SERVICE] Logout cache clear for user: \(userId), orgs: \(orgIdentifiers)")
        
        guard !orgIdentifiers.isEmpty else {
            print("🧹 [CACHE_SERVICE] ⚠️ No organizations specified, skipping cache clear")
            return
        }
        
        // IMPORTANT: Cache preservation for logout - DO NOT DELETE SUPABASE RECORDS
        print("🛡️ [CACHE_PRESERVE] Logout detected - preserving all ticket cache data for organizations: \(orgIdentifiers)")
        print("🛡️ [CACHE_PRESERVE] Ticket cache contains expensive Oracle guest check data - keeping for future sessions")
        
        // Return without actually clearing cache
        print("🧹 [CACHE_SERVICE] ✅ Logout completed - cache data preserved for future sessions")
    }
    
    /// Clear cache for specific organization only
    func clearCacheForOrganization(_ orgIdentifier: String) async {
        print("🧹 [CACHE_SERVICE] Clearing cache for organization: \(orgIdentifier)")
        
        do {
            try await supabase
                .from("daily_sales_cache_getguestchecks")
                .delete()
                .eq("org_identifier", value: orgIdentifier)
                .execute()
            
            print("🧹 [CACHE_SERVICE] ✅ Cache cleared for organization: \(orgIdentifier)")
        } catch {
            print("🧹 [CACHE_SERVICE] ⚠️ Error clearing organization cache: \(error.localizedDescription)")
        }
    }
    
    // MARK: - Configuration-Specific Local Cache Operations
    
    /// Get local cache entries for specific organization (configuration-aware)
    func getLocalCacheEntries(for orgIdentifier: String) async -> [GuestChecksCacheEntry] {
        guard let localCache = localCache else { return [] }
        return await localCache.getAllLocalCacheEntries(for: orgIdentifier)
    }
    
    /// Clear local cache for specific organization only (configuration-aware)
    func clearLocalCacheForConfiguration(_ orgIdentifier: String) async {
        guard let localCache = localCache else { return }
        await localCache.clearLocalCache(for: orgIdentifier)
    }
    
    /// Get local cache size for specific organization (configuration-aware)
    func getLocalCacheSize(for orgIdentifier: String) async -> String {
        guard let localCache = localCache else { return "0 bytes" }
        return await localCache.getCacheSize(for: orgIdentifier)
    }
    
    /// Get local cache item count for specific organization (configuration-aware)
    func getLocalCacheItemCount(for orgIdentifier: String) async -> Int {
        guard let localCache = localCache else { return 0 }
        return await localCache.getCacheItemCount(for: orgIdentifier)
    }
    
    // MARK: - Hybrid Cache Operations
    
    /// Hybrid save: Local first, then Supabase background sync
    func saveGuestChecksHybrid(
        orgIdentifier: String,
        locRef: String,
        busDt: Date,
        curUTC: String,
        guestChecks: [GuestCheck],
        configurationId: String? = nil
    ) async throws {
        
        // IMPORTANTE: Con il flag disableLocalCache = true, salva solo su Supabase
        if disableLocalCache {
            try await saveGuestChecks(
                orgIdentifier: orgIdentifier,
                locRef: locRef,
                busDt: busDt,
                curUTC: curUTC,
                guestChecks: guestChecks,
                configurationId: configurationId
            )
            return
        }
        
        // 1. Save to local cache immediately (FAST)
        try? await localCache?.saveGuestChecksLocally(
            orgIdentifier: orgIdentifier,
            locRef: locRef,
            busDt: busDt,
            curUTC: curUTC,
            guestChecks: guestChecks
        )
        
        // 2. Save to Supabase in background (fire-and-forget)
        Task {
            try? await self.saveGuestChecks(
                orgIdentifier: orgIdentifier,
                locRef: locRef,
                busDt: busDt,
                curUTC: curUTC,
                guestChecks: guestChecks,
                configurationId: configurationId
            )
        }
    }
    
    /// Hybrid read: Compare timestamps and use most recent data
    func getGuestChecksFromHybridCache(
        orgIdentifier: String,
        locRef: String,
        busDt: Date,
        configurationId: String? = nil
    ) async -> (curUTC: String?, guestChecks: [GuestCheck])? {
        
        // IMPORTANTE: Con il flag disableLocalCache = true, usa solo Supabase
        if disableLocalCache {
            return await getGuestChecksFromCache(
                orgIdentifier: orgIdentifier,
                locRef: locRef,
                busDt: busDt,
                configurationId: configurationId
            )
        }
        
        // 1. Get both local and Supabase data
        let localResult = await localCache?.getGuestChecksFromLocalCache(
            orgIdentifier: orgIdentifier,
            locRef: locRef,
            busDt: busDt
        )
        
        let supabaseResult = await getGuestChecksFromCache(
            orgIdentifier: orgIdentifier,
            locRef: locRef,
            busDt: busDt,
            configurationId: configurationId
        )
        
        // 2. Compare timestamps and use the most recent data
        if let local = localResult, let supabase = supabaseResult {
            // Both exist - compare timestamps
            let localTimestamp = local.curUTC ?? ""
            let supabaseTimestamp = supabase.curUTC ?? ""
            
            if localTimestamp >= supabaseTimestamp {
                // Local is newer or equal - use local
                print("📦 [HYBRID_CACHE] Using local cache (newer/equal) for \(locRef)")
                return local
            } else {
                // Supabase is newer - use Supabase and update local cache
                print("📦 [HYBRID_CACHE] Using Supabase cache (newer) for \(locRef), updating local cache")
                Task {
                    try? await localCache?.saveGuestChecksLocally(
                        orgIdentifier: orgIdentifier,
                        locRef: locRef,
                        busDt: busDt,
                        curUTC: supabase.curUTC ?? "",
                        guestChecks: supabase.guestChecks
                    )
                }
                return supabase
            }
        } else if let local = localResult {
            // Only local exists
            print("📦 [HYBRID_CACHE] Using local cache (only source) for \(locRef)")
            return local
        } else if let supabase = supabaseResult {
            // Only Supabase exists - populate local cache
            print("📦 [HYBRID_CACHE] Using Supabase cache (only source) for \(locRef), populating local cache")
            Task {
                try? await localCache?.saveGuestChecksLocally(
                    orgIdentifier: orgIdentifier,
                    locRef: locRef,
                    busDt: busDt,
                    curUTC: supabase.curUTC ?? "",
                    guestChecks: supabase.guestChecks
                )
            }
            return supabase
        }
        
        print("📦 [HYBRID_CACHE] No data found for \(locRef)")
        return nil
    }
    
    /// Hybrid batch read: Compare timestamps and use most recent data
    func getGuestChecksForAllLocationsHybrid(
        orgIdentifier: String,
        locRefs: [String],
        busDt: Date,
        configurationId: String? = nil
    ) async -> [String: [GuestCheck]] {
        
        // IMPORTANTE: Con il flag disableLocalCache = true, usa solo Supabase
        if disableLocalCache {
            return await getGuestChecksForAllLocations(
                orgIdentifier: orgIdentifier,
                locRefs: locRefs,
                busDt: busDt,
                configurationId: configurationId
            )
        }
        
        // 1. Get both local and Supabase data for all locations
        let localResults = await localCache?.getBatchGuestChecksFromLocalCache(
            orgIdentifier: orgIdentifier,
            locRefs: locRefs,
            busDt: busDt
        ) ?? [:]
        
        let supabaseResults = await getGuestChecksForAllLocations(
            orgIdentifier: orgIdentifier,
            locRefs: locRefs,
            busDt: busDt,
            configurationId: configurationId
        )
        
        print("📦 [HYBRID_BATCH] Local cache found \(localResults.count)/\(locRefs.count) locations")
        print("📦 [HYBRID_BATCH] Supabase cache found \(supabaseResults.count)/\(locRefs.count) locations")
        
        // 2. Compare timestamps for each location and use the most recent
        var finalResults: [String: [GuestCheck]] = [:]
        var localUpdates: [(String, [GuestCheck])] = []
        
        for locRef in locRefs {
            let localData = localResults[locRef]
            let supabaseData = supabaseResults[locRef]
            
            if let local = localData, let supabase = supabaseData {
                // Both exist - prefer Supabase as it's more reliable for batch operations
                // (timestamp comparison is complex in batch mode, so we default to Supabase)
                finalResults[locRef] = supabase
                localUpdates.append((locRef, supabase))
                print("📦 [HYBRID_BATCH] Using Supabase data for \(locRef) (both sources available)")
            } else if let local = localData {
                // Only local exists
                finalResults[locRef] = local
                print("📦 [HYBRID_BATCH] Using local data for \(locRef) (only local available)")
            } else if let supabase = supabaseData {
                // Only Supabase exists
                finalResults[locRef] = supabase
                localUpdates.append((locRef, supabase))
                print("📦 [HYBRID_BATCH] Using Supabase data for \(locRef) (only Supabase available)")
            }
        }
        
        // 3. Update local cache with Supabase data (where applicable)
        if !localUpdates.isEmpty {
            Task {
                for (locRef, guestChecks) in localUpdates {
                    try? await localCache?.saveGuestChecksLocally(
                        orgIdentifier: orgIdentifier,
                        locRef: locRef,
                        busDt: busDt,
                        curUTC: "", // curUTC not available in batch results
                        guestChecks: guestChecks
                    )
                }
                print("📦 [HYBRID_BATCH] Updated local cache for \(localUpdates.count) locations")
            }
        }
        
        return finalResults
    }
    
    /// Get local cache instance for management operations
    func getLocalCache() -> LocalTicketCacheService? {
        return localCache
    }
    
    // MARK: - Helper Methods
    
    /// Helper method per ottenere il configuration_id dalla configurazione attiva
    /// Questo metodo dovrebbe essere chiamato dai servizi che utilizzano TicketCacheService
    /// passando il configurationId della configurazione attualmente in uso
    private func getCurrentConfigurationId() -> String? {
        // Questo potrebbe essere gestito tramite dependency injection
        // o accesso a un servizio di configurazione condiviso
        // Per ora restituiamo nil e richiediamo che venga passato esplicitamente
        return nil
    }
}
