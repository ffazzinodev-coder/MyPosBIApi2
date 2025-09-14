import Foundation

@MainActor
class LocalTicketCacheService: ObservableObject {
    private let fileManager = FileManager.default
    private let cacheDir: URL
    
    init() {
        let cachesDir = fileManager.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        cacheDir = cachesDir.appendingPathComponent("FabioAppBI_TicketCache")
        try? fileManager.createDirectory(at: cacheDir, withIntermediateDirectories: true)
    }
    
    // MARK: - Local Cache Operations
    
    private func cacheKey(orgIdentifier: String, locRef: String, busDt: Date) -> String {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let busDtString = dateFormatter.string(from: busDt)
        return "\(orgIdentifier)-\(locRef)-\(busDtString).json"
    }
    
    func saveGuestChecksLocally(
        orgIdentifier: String,
        locRef: String,
        busDt: Date,
        curUTC: String,
        guestChecks: [GuestCheck]
    ) async throws {
        let cacheEntry = GuestChecksCacheEntry(
            orgIdentifier: orgIdentifier,
            locRef: locRef,
            busDt: DateFormatter.dateString(from: busDt),
            curUtc: curUTC,
            guestChecks: guestChecks,
            updatedAt: DateFormatter.timestampString(from: Date())
        )
        
        let data = try JSONEncoder().encode(cacheEntry)
        let filename = cacheKey(orgIdentifier: orgIdentifier, locRef: locRef, busDt: busDt)
        let fileURL = cacheDir.appendingPathComponent(filename)
        
        try data.write(to: fileURL)
    }
    
    func getGuestChecksFromLocalCache(
        orgIdentifier: String,
        locRef: String,
        busDt: Date
    ) async -> (curUTC: String?, guestChecks: [GuestCheck])? {
        let filename = cacheKey(orgIdentifier: orgIdentifier, locRef: locRef, busDt: busDt)
        let fileURL = cacheDir.appendingPathComponent(filename)
        
        guard fileManager.fileExists(atPath: fileURL.path) else { return nil }
        
        do {
            let data = try Data(contentsOf: fileURL)
            let cacheEntry = try JSONDecoder().decode(GuestChecksCacheEntry.self, from: data)
            return (curUTC: cacheEntry.curUtc, guestChecks: cacheEntry.guestChecks)
        } catch {
            print("📦 [LOCAL_CACHE] Read error: \(error.localizedDescription)")
            return nil
        }
    }
    
    // MARK: - Batch Operations
    
    func getBatchGuestChecksFromLocalCache(
        orgIdentifier: String,
        locRefs: [String],
        busDt: Date
    ) async -> [String: [GuestCheck]] {
        var results: [String: [GuestCheck]] = [:]
        
        for locRef in locRefs {
            if let cached = await getGuestChecksFromLocalCache(
                orgIdentifier: orgIdentifier,
                locRef: locRef,
                busDt: busDt
            ) {
                results[locRef] = cached.guestChecks
            }
        }
        
        return results
    }
    
    // MARK: - Cache Management
    
    func clearLocalCache() async {
        do {
            let contents = try fileManager.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: nil)
            for fileURL in contents {
                try fileManager.removeItem(at: fileURL)
            }
            print("📦 [LOCAL_CACHE] ✅ Local cache cleared successfully")
        } catch {
            print("📦 [LOCAL_CACHE] ❌ Failed to clear local cache: \(error.localizedDescription)")
        }
    }
    
    func getCacheSize() async -> String {
        do {
            let contents = try fileManager.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: [.fileSizeKey])
            var totalSize: Int64 = 0
            
            for fileURL in contents {
                let resourceValues = try fileURL.resourceValues(forKeys: [.fileSizeKey])
                if let fileSize = resourceValues.fileSize {
                    totalSize += Int64(fileSize)
                }
            }
            
            return ByteCountFormatter.string(fromByteCount: totalSize, countStyle: .file)
        } catch {
            return "Unknown"
        }
    }
    
    func getCacheItemCount() async -> Int {
        do {
            let contents = try fileManager.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: nil)
            return contents.count
        } catch {
            return 0
        }
    }
    
    func getAllLocalCacheEntries() async -> [GuestChecksCacheEntry] {
        do {
            let contents = try fileManager.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: nil)
            var entries: [GuestChecksCacheEntry] = []
            
            for fileURL in contents {
                guard fileURL.pathExtension == "json" else { continue }
                
                let data = try Data(contentsOf: fileURL)
                let entry = try JSONDecoder().decode(GuestChecksCacheEntry.self, from: data)
                entries.append(entry)
            }
            
            print("📦 [LOCAL_CACHE] Found \(entries.count) cache entries to sync")
            return entries
        } catch {
            print("📦 [LOCAL_CACHE] ❌ Error reading cache entries: \(error.localizedDescription)")
            return []
        }
    }
    
    // MARK: - Configuration-Specific Cache Operations
    
    /// Get all cache entries for a specific organization identifier
    func getAllLocalCacheEntries(for orgIdentifier: String) async -> [GuestChecksCacheEntry] {
        let allEntries = await getAllLocalCacheEntries()
        let filteredEntries = allEntries.filter { $0.orgIdentifier == orgIdentifier }
        
        print("📦 [LOCAL_CACHE] Found \(filteredEntries.count) cache entries for org: \(orgIdentifier)")
        
        // Debug: Show available dates for this org
        let uniqueDates = Set(filteredEntries.map { $0.busDt }).sorted()
        print("📦 [LOCAL_CACHE] Available dates for org \(orgIdentifier): \(uniqueDates)")
        
        // Debug: Show location references for each date
        for date in uniqueDates.prefix(5) { // Show first 5 dates
            let entriesForDate = filteredEntries.filter { $0.busDt == date }
            let locRefs = entriesForDate.map { $0.locRef }.sorted()
            print("📦 [LOCAL_CACHE] Date \(date): \(entriesForDate.count) entries, locations: \(locRefs)")
        }
        
        return filteredEntries
    }
    
    /// Clear cache only for a specific organization identifier
    func clearLocalCache(for orgIdentifier: String) async {
        do {
            let contents = try fileManager.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: nil)
            var deletedCount = 0
            
            for fileURL in contents {
                guard fileURL.pathExtension == "json" else { continue }
                
                // Read the entry to check orgIdentifier
                let data = try Data(contentsOf: fileURL)
                let entry = try JSONDecoder().decode(GuestChecksCacheEntry.self, from: data)
                
                if entry.orgIdentifier == orgIdentifier {
                    try fileManager.removeItem(at: fileURL)
                    deletedCount += 1
                }
            }
            
            print("📦 [LOCAL_CACHE] ✅ Cleared \(deletedCount) cache entries for org: \(orgIdentifier)")
        } catch {
            print("📦 [LOCAL_CACHE] ❌ Failed to clear cache for org \(orgIdentifier): \(error.localizedDescription)")
        }
    }
    
    /// Get cache size for a specific organization identifier
    func getCacheSize(for orgIdentifier: String) async -> String {
        do {
            let contents = try fileManager.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: [.fileSizeKey])
            var totalSize: Int64 = 0
            
            for fileURL in contents {
                guard fileURL.pathExtension == "json" else { continue }
                
                // Read the entry to check orgIdentifier
                let data = try Data(contentsOf: fileURL)
                let entry = try JSONDecoder().decode(GuestChecksCacheEntry.self, from: data)
                
                if entry.orgIdentifier == orgIdentifier {
                    let resourceValues = try fileURL.resourceValues(forKeys: [.fileSizeKey])
                    if let fileSize = resourceValues.fileSize {
                        totalSize += Int64(fileSize)
                    }
                }
            }
            
            return ByteCountFormatter.string(fromByteCount: totalSize, countStyle: .file)
        } catch {
            return "Unknown"
        }
    }
    
    /// Get cache item count for a specific organization identifier
    func getCacheItemCount(for orgIdentifier: String) async -> Int {
        let entries = await getAllLocalCacheEntries(for: orgIdentifier)
        return entries.count
    }
}

// MARK: - Extensions
extension DateFormatter {
    static func dateString(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
    
    static func timestampString(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss+00:00"
        formatter.timeZone = TimeZone(abbreviation: "UTC")
        return formatter.string(from: date)
    }
}