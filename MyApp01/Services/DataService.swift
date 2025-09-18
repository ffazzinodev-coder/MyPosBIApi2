import Foundation

struct TopLocation {
    var code: String
    var name: String
    var revenue: Double
    var orders: Int
}

struct SalesData {
    var revenue: Double
    var orders: Int
    var conversion: Double
    var topLocations: [TopLocation]
}

struct DailyPoint: Identifiable {
    var id: Date { date }
    var date: Date
    var revenue: Double
}

struct WeeklySeries {
    var all: [DailyPoint]
    var byLocation: [String: [DailyPoint]] // key: locRef
}

final class DataService {
    static let shared = DataService()

    private init() {}

    func fetchSales(businessDate: Date, userId: String, configurationId: String) async throws -> SalesData {
        let date = Self.formatter.string(from: businessDate)
        #if DEBUG
        print("[DataService] fetchSales date=\(date) user=\(userId.prefix(8)) config=\(configurationId.prefix(8)))")
        #endif

        #if canImport(Supabase)
        #if DEBUG
        print("[DataService] Using Supabase client")
        #endif
        return try await fetchFromSupabase(date: date, userId: userId, configurationId: configurationId)
        #else
        throw DataServiceGenericError.supabaseUnavailable
        #endif
    }

    func fetchWeeklySeries(endingAt endDate: Date, configurationId: String, userId: UUID) async throws -> WeeklySeries {
        let dates = Self.lastSevenDates(endingAt: endDate)
        #if DEBUG
        let fmt = Self.formatter; print("[DataService] fetchWeeklySeries range=\(fmt.string(from: dates.first!))..\(fmt.string(from: dates.last!)) config=\(configurationId.prefix(8)))")
        #endif
        
        // CONTROLLO FLAG: Device Memory vs Supabase
        let useDeviceMemory = DeviceMemoryManager.isDeviceMemoryOnlyEnabled(for: userId)
        
        if useDeviceMemory {
            // Leggi da memoria del device
            return try await fetchWeeklyFromDeviceMemory(dates: dates, configurationId: configurationId)
        } else {
            // Leggi da Supabase (codice esistente)
            #if canImport(Supabase)
            return try await fetchWeeklyFromSupabase(dates: dates, configurationId: configurationId)
            #else
            let zeros = dates.map { DailyPoint(date: $0, revenue: 0) }
            return WeeklySeries(all: zeros, byLocation: [:])
            #endif
        }
    }

    // MARK: - Helpers
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static func lastSevenDates(endingAt end: Date) -> [Date] {
        var dates: [Date] = []
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)! // align to backend (UTC) to avoid off-by-one
        let endDay = cal.startOfDay(for: end)
        for i in stride(from: 6, through: 0, by: -1) {
            if let d = cal.date(byAdding: .day, value: -i, to: endDay) { dates.append(d) }
        }
        return dates
    }

}

#if !canImport(Supabase)
enum DataServiceGenericError: Error, LocalizedError {
    case supabaseUnavailable
    var errorDescription: String? {
        switch self {
        case .supabaseUnavailable:
            return "Supabase SDK non disponibile nel target: impossibile caricare i dati reali."
        }
    }
}
#endif

#if canImport(Supabase)
import Supabase

enum DataServiceError: Error, LocalizedError {
    case noDataFound(String)
    var errorDescription: String? {
        switch self {
        case .noDataFound(let date):
            return "Nessun dato trovato per \(date). Verifica RLS/policy e la data."
        }
    }
}

extension DataService {
    private var client: SupabaseClient { SupabaseManager.shared.client }

    fileprivate func fetchFromSupabase(date: String, userId: String, configurationId: String) async throws -> SalesData {
        // CONTROLLO FLAG: Device Memory vs Supabase
        guard let userUUID = UUID(uuidString: userId) else {
            throw NSError(domain: "DataService", code: 0, userInfo: [NSLocalizedDescriptionKey: "Invalid user ID"])
        }
        
        let useDeviceMemory = DeviceMemoryManager.isDeviceMemoryOnlyEnabled(for: userUUID)
        
        if useDeviceMemory {
            // Leggi da memoria del device
            return try await fetchFromDeviceMemory(date: date, configurationId: configurationId)
        } else {
            // Leggi da Supabase (codice esistente)
            return try await fetchFromSupabaseView(date: date, configurationId: configurationId)
        }
    }
    
    private func fetchFromSupabaseView(date: String, configurationId: String) async throws -> SalesData {
        struct ViewRow: Decodable {
            let loc_ref: String
            let location_name: String
            let total_sales: Double
            let total_tickets: Int
        }

        #if DEBUG
        print("[Supabase] Query daily_sales_cache_bylocref_view date=\(date) config=\(configurationId.prefix(8)))")
        #endif
        let rows: [ViewRow] = try await client
            .schema("public")
            .from("daily_sales_cache_bylocref_view")
            .select("loc_ref, location_name, total_sales, total_tickets")
            .eq("configuration_id", value: configurationId)
            .eq("business_date", value: date)
            .execute()
            .value

        #if DEBUG
        print("[Supabase] rows fetched: \(rows.count)")
        #endif
        guard !rows.isEmpty else { throw DataServiceError.noDataFound(date) }

        let revenue = rows.reduce(0.0) { $0 + $1.total_sales }
        let orders = rows.reduce(0) { $0 + $1.total_tickets }
        let top: [TopLocation] = rows
            .sorted(by: { $0.total_sales > $1.total_sales })
            .map { TopLocation(code: $0.loc_ref, name: $0.location_name, revenue: $0.total_sales, orders: $0.total_tickets) }
        let conversion = 0.0 // non disponibile nel payload; lasciamo 0 per ora
        #if DEBUG
        print("[Supabase] Parsed revenue=\(revenue) orders=\(orders) topCount=\(top.count)")
        #endif
        return SalesData(revenue: revenue, orders: orders, conversion: conversion, topLocations: top)
    }
    
    private func fetchFromDeviceMemory(date: String, configurationId: String) async throws -> SalesData {
        guard let configUUID = UUID(uuidString: configurationId) else { 
            throw NSError(domain: "DataService", code: 0, userInfo: [NSLocalizedDescriptionKey: "Invalid configuration id"]) 
        }
        
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        guard let businessDate = dateFormatter.date(from: date) else {
            throw NSError(domain: "DataService", code: 0, userInfo: [NSLocalizedDescriptionKey: "Invalid date format"])
        }
        
        // Ottieni org_identifier dalla configurazione
        let orgIdentifier = try await getOrgIdentifier(for: configUUID)
        
        let (revenue, orders, locations) = DeviceMemoryManager.shared.fetchSalesData(
            org: orgIdentifier,
            date: businessDate,
            configId: configUUID
        )
        
        // Converti LocationData in TopLocation
        let topLocations = locations
            .sorted(by: { $0.revenue > $1.revenue })
            .map { TopLocation(code: $0.locRef, name: $0.name, revenue: $0.revenue, orders: $0.orders) }
        
        #if DEBUG
        print("[DeviceMemory] Fetched revenue=\(revenue) orders=\(orders) topCount=\(topLocations.count)")
        #endif
        
        return SalesData(revenue: revenue, orders: orders, conversion: 0.0, topLocations: topLocations)
    }
    
    private func getOrgIdentifier(for configId: UUID) async throws -> String {
        struct ConfigRow: Decodable {
            let org_identifier: String
        }
        
        let rows: [ConfigRow] = try await client
            .from("biapi_configurations")
            .select("org_identifier")
            .eq("id", value: configId.uuidString)
            .limit(1)
            .execute()
            .value
        
        guard let config = rows.first else {
            throw NSError(domain: "DataService", code: 0, userInfo: [NSLocalizedDescriptionKey: "Configuration not found"])
        }
        
        return config.org_identifier
    }
    
    private func fetchWeeklyFromDeviceMemory(dates: [Date], configurationId: String) async throws -> WeeklySeries {
        // Recupera org_identifier dalla configurazione
        let orgIdentifier = try await getOrgIdentifier(for: UUID(uuidString: configurationId)!)
        
        // Usa DeviceMemoryManager per leggere le serie settimanali
        return try await DeviceMemoryManager.shared.fetchWeeklySeries(
            org: orgIdentifier,
            dates: dates,
            configId: UUID(uuidString: configurationId)!
        )
    }
}

extension DataService {
    fileprivate func fetchWeeklyFromSupabase(dates: [Date], configurationId: String) async throws -> WeeklySeries {
        struct ViewRow: Decodable {
            let business_date: String
            let loc_ref: String
            let total_sales: Double
        }

        let start = Self.formatter.string(from: dates.first!)
        let end = Self.formatter.string(from: dates.last!)
        #if DEBUG
        print("[Supabase] Weekly query date=\(start)..\(end) config=\(configurationId.prefix(8)))")
        #endif
        let rows: [ViewRow] = try await client
            .schema("public")
            .from("daily_sales_cache_bylocref_view")
            .select("business_date, loc_ref, total_sales")
            .eq("configuration_id", value: configurationId)
            .gte("business_date", value: start)
            .lte("business_date", value: end)
            .order("business_date", ascending: true)
            .execute()
            .value

        var allMap: [String: Double] = [:] // dateStr -> totalSales
        var byLocMap: [String: [String: Double]] = [:] // locRef -> (dateStr -> sales)

        for row in rows {
            // Aggregate total sales per date
            allMap[row.business_date, default: 0] += row.total_sales
            
            // Aggregate sales per location per date
            var perDate = byLocMap[row.loc_ref] ?? [:]
            perDate[row.business_date, default: 0] += row.total_sales
            byLocMap[row.loc_ref] = perDate
        }

        let seriesAll: [DailyPoint] = dates.map { d in
            let ds = Self.formatter.string(from: d)
            return DailyPoint(date: d, revenue: allMap[ds] ?? 0)
        }

        var seriesByLoc: [String: [DailyPoint]] = [:]
        for (loc, map) in byLocMap {
            seriesByLoc[loc] = dates.map { d in
                let ds = Self.formatter.string(from: d)
                return DailyPoint(date: d, revenue: map[ds] ?? 0)
            }
        }

        return WeeklySeries(all: seriesAll, byLocation: seriesByLoc)
    }
}

final class SupabaseManager {
    static let shared = SupabaseManager()
    let client: SupabaseClient

    private init() {
        let urlString = Bundle.main.object(forInfoDictionaryKey: "SUPABASE_URL") as? String ?? ""
        let anonKey = Bundle.main.object(forInfoDictionaryKey: "SUPABASE_ANON_KEY") as? String ?? ""
        guard !urlString.isEmpty, let url = URL(string: urlString), !anonKey.isEmpty else {
            fatalError("Missing SUPABASE_URL or SUPABASE_ANON_KEY in Info.plist. Add them to the target Info.")
        }
        client = SupabaseClient(supabaseURL: url, supabaseKey: anonKey)
        #if DEBUG
        print("[Supabase] Configured for host: \(url.host ?? url.absoluteString)")
        #endif
    }
}
#endif
