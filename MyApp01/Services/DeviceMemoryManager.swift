import Foundation

/// Gestisce la memorizzazione dei dati in memoria del device per bypassare Supabase
class DeviceMemoryManager {
    static let shared = DeviceMemoryManager()
    
    private init() {}
    
    // MARK: - Strutture Dati
    
    struct MemoryCache {
        let orgIdentifier: String
        let configurationId: UUID
        let businessDate: Date
        let lastUpdated: Date
        
        // Mappe per curUTC e guest checks
        var curUTCMap: [String: String] = [:]  // locRef -> curUTC
        var guestChecksMap: [String: [RefreshService.GuestCheck]] = [:]  // locRef -> [GuestCheck]
        var aggregateMap: [String: (sales: Double, tickets: Int, name: String)] = [:]
        
        init(orgIdentifier: String, configurationId: UUID, businessDate: Date) {
            self.orgIdentifier = orgIdentifier
            self.configurationId = configurationId
            self.businessDate = businessDate
            self.lastUpdated = Date()
        }
    }
    
    // MARK: - Cache Principale
    
    private var memoryCache: [String: MemoryCache] = [:]
    private let queue = DispatchQueue(label: "com.myapp.memorymanager", attributes: .concurrent)
    
    // MARK: - Chiavi di Accesso
    
    private func cacheKey(org: String, configId: UUID, date: Date) -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        return "\(org)_\(configId.uuidString)_\(df.string(from: date))"
    }
    
    // MARK: - Gestione Flag
    
    static func isDeviceMemoryOnlyEnabled(for userId: UUID) -> Bool {
        UserDefaults.standard.bool(forKey: "use_device_memory_only_\(userId.uuidString)")
    }
    
    static func setDeviceMemoryOnly(_ enabled: Bool, for userId: UUID) {
        UserDefaults.standard.set(enabled, forKey: "use_device_memory_only_\(userId.uuidString)")
        print("🔧 [MEMORY] Device memory only flag set to \(enabled) for user \(userId.uuidString)")
    }
    
    // MARK: - Operazioni di Lettura (Sostituiscono Supabase)
    
    /// Sostituisce loadCurUTCMap per memoria del device
    func loadCurUTCMap(org: String, date: Date, configId: UUID, locRefs: [String]) -> [String: String] {
        return queue.sync {
            let key = cacheKey(org: org, configId: configId, date: date)
            guard let cache = memoryCache[key] else { 
                print("🔧 [MEMORY] No cache found for key: \(key)")
                return [:] 
            }
            
            var result: [String: String] = [:]
            for locRef in locRefs {
                result[locRef] = cache.curUTCMap[locRef]
            }
            
            print("🔧 [MEMORY] Loaded curUTC for \(result.count)/\(locRefs.count) locations from memory")
            return result
        }
    }
    
    /// Sostituisce loadExistingCacheForLocs per memoria del device
    func loadExistingCache(org: String, date: Date, configId: UUID, locRefs: [String]) -> ([String: String], [String: [RefreshService.GuestCheck]]) {
        return queue.sync {
            let key = cacheKey(org: org, configId: configId, date: date)
            guard let cache = memoryCache[key] else { 
                print("🔧 [MEMORY] No cache found for key: \(key)")
                return ([:], [:]) 
            }
            
            var curUTCMap: [String: String] = [:]
            var checksMap: [String: [RefreshService.GuestCheck]] = [:]
            
            for locRef in locRefs {
                curUTCMap[locRef] = cache.curUTCMap[locRef]
                checksMap[locRef] = cache.guestChecksMap[locRef] ?? []
            }
            
            print("🔧 [MEMORY] Loaded existing cache for \(curUTCMap.count)/\(locRefs.count) locations from memory")
            return (curUTCMap, checksMap)
        }
    }
    
    /// Sostituisce loadExistingAggregate per memoria del device
    func loadExistingAggregate(org: String, date: Date, configId: UUID) -> [String: (sales: Double, tickets: Int, name: String)] {
        return queue.sync {
            let key = cacheKey(org: org, configId: configId, date: date)
            guard let cache = memoryCache[key] else { 
                print("🔧 [MEMORY] No aggregate cache found for key: \(key)")
                return [:] 
            }
            
            print("🔧 [MEMORY] Loaded existing aggregate for \(cache.aggregateMap.count) locations from memory")
            return cache.aggregateMap
        }
    }
    
    // MARK: - Operazioni di Scrittura (Sostituiscono Supabase)
    
    /// Salva i dati in memoria invece che su Supabase
    func saveCache(org: String, date: Date, configId: UUID, 
                  curUTCMap: [String: String], 
                  guestChecksMap: [String: [RefreshService.GuestCheck]], 
                  aggregateMap: [String: (sales: Double, tickets: Int, name: String)]) {
        queue.async(flags: .barrier) {
            let key = self.cacheKey(org: org, configId: configId, date: date)
            
            self.memoryCache[key] = MemoryCache(
                orgIdentifier: org,
                configurationId: configId,
                businessDate: date
            )
            
            // Aggiorna i dati
            self.memoryCache[key]?.curUTCMap = curUTCMap
            self.memoryCache[key]?.guestChecksMap = guestChecksMap
            self.memoryCache[key]?.aggregateMap = aggregateMap
            
            print("🔧 [MEMORY] Saved cache for key: \(key) with \(curUTCMap.count) locations")
        }
    }
    
    /// Aggiorna solo l'aggregato in memoria
    func updateAggregate(org: String, date: Date, configId: UUID, aggregateMap: [String: (sales: Double, tickets: Int, name: String)]) {
        queue.async(flags: .barrier) {
            let key = self.cacheKey(org: org, configId: configId, date: date)
            
            if self.memoryCache[key] != nil {
                self.memoryCache[key]?.aggregateMap = aggregateMap
                print("🔧 [MEMORY] Updated aggregate for key: \(key) with \(aggregateMap.count) locations")
            } else {
                print("🔧 [MEMORY] Warning: Trying to update aggregate for non-existent cache key: \(key)")
            }
        }
    }
    
    // MARK: - Operazioni di Lettura per UI
    
    /// Legge i dati per DataService.fetchFromSupabase
    func fetchSalesData(org: String, date: Date, configId: UUID) -> (revenue: Double, orders: Int, locations: [LocationData]) {
        return queue.sync {
            let key = cacheKey(org: org, configId: configId, date: date)
            guard let cache = memoryCache[key] else { 
                print("🔧 [MEMORY] No sales data found for key: \(key)")
                return (revenue: 0, orders: 0, locations: [])
            }
            
            let locations = cache.aggregateMap.map { (locRef, data) in
                LocationData(locRef: locRef, name: data.name, revenue: data.sales, orders: data.tickets)
            }
            
            let totalRevenue = cache.aggregateMap.values.reduce(0) { $0 + $1.sales }
            let totalOrders = cache.aggregateMap.values.reduce(0) { $0 + $1.tickets }
            
            print("🔧 [MEMORY] Fetched sales data: \(totalRevenue) revenue, \(totalOrders) orders, \(locations.count) locations")
            return (revenue: totalRevenue, orders: totalOrders, locations: locations)
        }
    }
    
    /// Legge i dati per TicketService.fetchLocationsAndTotals
    func fetchLocationsAndTotals(org: String, date: Date, configId: UUID) -> [TopLocation] {
        return queue.sync {
            let key = cacheKey(org: org, configId: configId, date: date)
            guard let cache = memoryCache[key] else { 
                print("🔧 [MEMORY] No locations data found for key: \(key)")
                return []
            }
            
            let locations = cache.aggregateMap.map { (locRef, data) in
                TopLocation(locRef: locRef, name: data.name, revenue: data.sales, orders: data.tickets)
            }.sorted { $0.revenue > $1.revenue }
            
            print("🔧 [MEMORY] Fetched \(locations.count) locations and totals")
            return locations
        }
    }
    
    /// Legge i dati per TicketService.fetchFullDayRevenue
    func fetchFullDayRevenue(org: String, date: Date, configId: UUID, locRef: String? = nil) -> Double {
        return queue.sync {
            let key = cacheKey(org: org, configId: configId, date: date)
            guard let cache = memoryCache[key] else { 
                print("🔧 [MEMORY] No revenue data found for key: \(key)")
                return 0.0
            }
            
            if let locRef = locRef {
                // Revenue per location specifica
                let revenue = cache.aggregateMap[locRef]?.sales ?? 0.0
                print("🔧 [MEMORY] Fetched revenue for location \(locRef): \(revenue)")
                return revenue
            } else {
                // Revenue totale
                let totalRevenue = cache.aggregateMap.values.reduce(0) { $0 + $1.sales }
                print("🔧 [MEMORY] Fetched total revenue: \(totalRevenue)")
                return totalRevenue
            }
        }
    }
    
    // MARK: - Gestione Memoria
    
    /// Pulisce la cache per liberare memoria
    func clearCache() {
        queue.async(flags: .barrier) {
            let count = self.memoryCache.count
            self.memoryCache.removeAll()
            print("🔧 [MEMORY] Cleared \(count) cache entries")
        }
    }
    
    /// Pulisce la cache per una configurazione specifica
    func clearCache(for configId: UUID) {
        queue.async(flags: .barrier) {
            let keysToRemove = self.memoryCache.keys.filter { $0.contains(configId.uuidString) }
            for key in keysToRemove {
                self.memoryCache.removeValue(forKey: key)
            }
            print("🔧 [MEMORY] Cleared \(keysToRemove.count) cache entries for config \(configId.uuidString)")
        }
    }
    
    /// Legge i dati per serie settimanali (DataService.fetchWeeklyFromSupabase)
    func fetchWeeklySeries(org: String, dates: [Date], configId: UUID) -> WeeklySeries {
        return queue.sync {
            var allMap: [String: Double] = [:] // dateStr -> totalSales
            var byLocMap: [String: [String: Double]] = [:] // locRef -> (dateStr -> sales)
            
            let dateFormatter = DateFormatter()
            dateFormatter.dateFormat = "yyyy-MM-dd"
            
            // Raccogli dati da tutte le date nella cache
            for date in dates {
                let key = cacheKey(org: org, configId: configId, date: date)
                guard let cache = memoryCache[key] else { continue }
                
                let dateStr = dateFormatter.string(from: date)
                
                // Aggrega per data
                let dayTotal = cache.aggregateMap.values.reduce(0) { $0 + $1.sales }
                allMap[dateStr] = dayTotal
                
                // Aggrega per location per data
                for (locRef, data) in cache.aggregateMap {
                    var perDate = byLocMap[locRef] ?? [:]
                    perDate[dateStr] = data.sales
                    byLocMap[locRef] = perDate
                }
            }
            
            // Crea serie per tutte le location
            let seriesAll = dates.map { date in
                let dateStr = dateFormatter.string(from: date)
                return DailyPoint(date: date, revenue: allMap[dateStr] ?? 0)
            }
            
            // Crea serie per location
            let seriesByLoc = byLocMap.mapValues { locData in
                dates.map { date in
                    let dateStr = dateFormatter.string(from: date)
                    return DailyPoint(date: date, revenue: locData[dateStr] ?? 0)
                }
            }
            
            print("🔧 [MEMORY] Fetched weekly series: \(seriesAll.count) days, \(seriesByLoc.count) locations")
            return WeeklySeries(all: seriesAll, byLocation: seriesByLoc)
        }
    }
    
    /// Restituisce informazioni sulla cache
    func getCacheInfo() -> (totalEntries: Int, totalLocations: Int, memoryUsage: String) {
        return queue.sync {
            let totalEntries = memoryCache.count
            let totalLocations = memoryCache.values.reduce(0) { $0 + $1.aggregateMap.count }
            
            // Stima approssimativa dell'uso di memoria
            let estimatedSize = totalEntries * 1024 // 1KB per entry (stima)
            let memoryUsage = ByteCountFormatter.string(fromByteCount: Int64(estimatedSize), countStyle: .memory)
            
            return (totalEntries, totalLocations, memoryUsage)
        }
    }
}

// MARK: - Estensioni per Tipi Esistenti

extension DeviceMemoryManager {
    struct LocationData {
        let locRef: String
        let name: String
        let revenue: Double
        let orders: Int
    }
    
    struct TopLocation {
        let locRef: String
        let name: String
        let revenue: Double
        let orders: Int
    }
}
