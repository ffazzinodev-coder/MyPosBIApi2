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

    func fetchWeeklySeries(endingAt endDate: Date, configurationId: String) async throws -> WeeklySeries {
        let dates = Self.lastSevenDates(endingAt: endDate)
        #if DEBUG
        let fmt = Self.formatter; print("[DataService] fetchWeeklySeries range=\(fmt.string(from: dates.first!))..\(fmt.string(from: dates.last!)) config=\(configurationId.prefix(8)))")
        #endif
        #if canImport(Supabase)
        return try await fetchWeeklyFromSupabase(dates: dates, configurationId: configurationId)
        #else
        let zeros = dates.map { DailyPoint(date: $0, revenue: 0) }
        return WeeklySeries(all: zeros, byLocation: [:])
        #endif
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
        struct ApiResponse: Decodable {
            struct DailyTotal: Decodable {
                let locRef: String
                let totalTax: Double?
                let salesAmount: Double
                let ticketCount: Int
                let locationName: String
            }
            let totalTax: Double?
            let totalSales: Double
            let totalTickets: Int?
            let dailyTotals: [DailyTotal]
        }

        struct Row: Decodable { let api_response: ApiResponse }

        #if DEBUG
        print("[Supabase] Query daily_sales_cache_bylocref date=\(date) config=\(configurationId.prefix(8)))")
        #endif
        let rows: [Row] = try await client
            .schema("public")
            .from("daily_sales_cache_bylocref")
            .select("api_response")
            .eq("configuration_id", value: configurationId)
            .eq("business_date", value: date)
            .limit(1)
            .execute()
            .value

        #if DEBUG
        print("[Supabase] rows fetched: \(rows.count)")
        #endif
        guard let first = rows.first else { throw DataServiceError.noDataFound(date) }

        let api = first.api_response
        let revenue = api.totalSales
        let orders = api.totalTickets ?? api.dailyTotals.reduce(0) { $0 + $1.ticketCount }
        let top: [TopLocation] = api.dailyTotals
            .sorted(by: { $0.salesAmount > $1.salesAmount })
            .map { TopLocation(code: $0.locRef, name: $0.locationName, revenue: $0.salesAmount, orders: $0.ticketCount) }
        let conversion = 0.0 // non disponibile nel payload; lasciamo 0 per ora
        #if DEBUG
        print("[Supabase] Parsed revenue=\(revenue) orders=\(orders) topCount=\(top.count)")
        #endif
        return SalesData(revenue: revenue, orders: orders, conversion: conversion, topLocations: top)
    }
}

extension DataService {
    fileprivate func fetchWeeklyFromSupabase(dates: [Date], configurationId: String) async throws -> WeeklySeries {
        struct ApiResponse: Decodable {
            struct DailyTotal: Decodable {
                let locRef: String
                let salesAmount: Double
                let locationName: String
            }
            let totalSales: Double
            let dailyTotals: [DailyTotal]
        }
        struct Row: Decodable { let business_date: String; let api_response: ApiResponse }

        let start = Self.formatter.string(from: dates.first!)
        let end = Self.formatter.string(from: dates.last!)
        #if DEBUG
        print("[Supabase] Weekly query date=\(start)..\(end) config=\(configurationId.prefix(8)))")
        #endif
        let rows: [Row] = try await client
            .schema("public")
            .from("daily_sales_cache_bylocref")
            .select("business_date, api_response")
            .eq("configuration_id", value: configurationId)
            .gte("business_date", value: start)
            .lte("business_date", value: end)
            .order("business_date", ascending: true)
            .execute()
            .value

        var allMap: [String: Double] = [:] // dateStr -> totalSales
        var byLocMap: [String: [String: Double]] = [:] // locRef -> (dateStr -> sales)

        for row in rows {
            allMap[row.business_date] = row.api_response.totalSales
            for dt in row.api_response.dailyTotals {
                var perDate = byLocMap[dt.locRef] ?? [:]
                perDate[row.business_date] = dt.salesAmount
                byLocMap[dt.locRef] = perDate
            }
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
