import Foundation
#if canImport(Supabase)
import Supabase
#endif

struct TicketSummary: Identifiable, Decodable {
    var id: Int { guestCheckId }
    let guestCheckId: Int
    let chkNum: Int?
    let chkTtl: Double
    let clsdFlag: Bool?
    let clsdLcl: String?
    let opnLcl: String?
    let otNum: Int?
    let cancelFlag: Bool
}

final class TicketService {
    static let shared = TicketService()
    private init() {}

    #if canImport(Supabase)
    private var client: SupabaseClient { SupabaseManager.shared.client }
    private lazy var urlSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 60
        cfg.timeoutIntervalForResource = 180
        cfg.waitsForConnectivity = true
        return URLSession(configuration: cfg)
    }()

    private struct FullConfiguration: Decodable { let id: String; let base_url: String; let org_identifier: String }
    private func loadConfig(_ configurationId: String) async throws -> FullConfiguration {
        let rows: [FullConfiguration] = try await client
            .from("biapi_configurations")
            .select("id, base_url, org_identifier")
            .eq("id", value: configurationId)
            .limit(1)
            .execute()
            .value
        guard let cfg = rows.first else { throw NSError(domain: "Tickets", code: 0, userInfo: [NSLocalizedDescriptionKey: "Configurazione non trovata"]) }
        return cfg
    }
    private struct TokenRow: Decodable { let access_token: String }
    private func loadToken(_ configurationId: String) async throws -> String {
        let rows: [TokenRow] = try await client
            .from("biapi_tokens")
            .select("access_token")
            .eq("configuration_id", value: configurationId)
            .order("updated_at", ascending: false)
            .limit(1)
            .execute()
            .value
        guard let tok = rows.first?.access_token, !tok.isEmpty else { throw NSError(domain: "Tickets", code: 0, userInfo: [NSLocalizedDescriptionKey: "Token non trovato"]) }
        return tok
    }

    func fetchLocationsAndTotals(date: Date, configurationId: String, userId: UUID) async throws -> [TopLocation] {
        // CONTROLLO FLAG: Device Memory vs Supabase
        let useDeviceMemory = DeviceMemoryManager.isDeviceMemoryOnlyEnabled(for: userId)
        
        if useDeviceMemory {
            // Leggi da memoria del device
            return try await fetchLocationsAndTotalsFromMemory(date: date, configurationId: configurationId)
        } else {
            // Leggi da Supabase (codice esistente)
            return try await fetchLocationsAndTotalsFromSupabase(date: date, configurationId: configurationId)
        }
    }
    
    private func fetchLocationsAndTotalsFromSupabase(date: Date, configurationId: String) async throws -> [TopLocation] {
        struct ViewRow: Decodable {
            let loc_ref: String
            let location_name: String
            let total_sales: Double
            let total_tickets: Int
        }

        let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"
        let day = df.string(from: date)
        let rows: [ViewRow] = try await client
            .from("daily_sales_cache_bylocref_view")
            .select("loc_ref, location_name, total_sales, total_tickets")
            .eq("configuration_id", value: configurationId)
            .eq("business_date", value: day)
            .execute()
            .value
        return rows
            .sorted(by: { $0.total_sales > $1.total_sales })
            .map { TopLocation(code: $0.loc_ref, name: $0.location_name, revenue: $0.total_sales, orders: $0.total_tickets) }
    }
    
    private func fetchLocationsAndTotalsFromMemory(date: Date, configurationId: String) async throws -> [TopLocation] {
        guard let configUUID = UUID(uuidString: configurationId) else { 
            throw NSError(domain: "TicketService", code: 0, userInfo: [NSLocalizedDescriptionKey: "Invalid configuration id"]) 
        }
        
        // Ottieni org_identifier dalla configurazione
        let orgIdentifier = try await getOrgIdentifier(for: configUUID)
        
        let memoryLocations = DeviceMemoryManager.shared.fetchLocationsAndTotals(
            org: orgIdentifier,
            date: date,
            configId: configUUID
        )
        
        // Converti da DeviceMemoryManager.TopLocation a TicketService.TopLocation
        return memoryLocations.map { TopLocation(code: $0.locRef, name: $0.name, revenue: $0.revenue, orders: $0.orders) }
    }

    func fetchTickets(date: Date, configurationId: String, locRef: String) async throws -> [TicketSummary] {
        struct Row: Decodable {
            let guest_checks: [TicketSummary]
        }
        let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"
        let day = df.string(from: date)
        let rows: [Row] = try await client
            .from("daily_sales_cache_getguestchecks")
            .select("guest_checks")
            .eq("configuration_id", value: configurationId)
            .eq("bus_dt", value: day)
            .eq("loc_ref", value: locRef)
            .limit(1)
            .execute()
            .value
        guard let first = rows.first else { return [] }
        return first.guest_checks
            .filter { $0.cancelFlag == false }
            .sorted(by: { $0.chkTtl > $1.chkTtl })
    }

    struct HourlyPoint: Identifiable {
        var id: Int { hour }
        let hour: Int   // 0-23
        let revenue: Double
    }

    /// Aggregate total sales by hour for the given date.
    /// If `locRef` is provided, restrict to that location; otherwise aggregates across all locations.
    /// Uses `CLSDLCL` (mapped to `clsdLcl`) to extract the local closing hour per guest check.
    func fetchHourlySales(date: Date, configurationId: String, locRef: String? = nil) async throws -> [HourlyPoint] {
        struct Row: Decodable { let guest_checks: [TicketSummary] }
        let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"
        let day = df.string(from: date)
        // Fetch rows for the date/configuration (optionally for a single location), then flatten
        var req = client
            .from("daily_sales_cache_getguestchecks")
            .select("guest_checks")
            .eq("configuration_id", value: configurationId)
            .eq("bus_dt", value: day)
        if let locRef, !locRef.isEmpty {
            req = req.eq("loc_ref", value: locRef)
        }
        let rows: [Row] = try await req.execute().value

        var buckets: [Int: Double] = Dictionary(uniqueKeysWithValues: (0...23).map { ($0, 0) })

        func parseHour(from clsd: String?) -> Int? {
            guard let s = clsd, !s.isEmpty else { return nil }
            // Accept formats like "HH:mm:ss" or ISO-like "yyyy-MM-dd'T'HH:mm:ss" or "yyyy-MM-dd HH:mm:ss"
            // Fast parse for hour:
            if s.count >= 2, let h = Int(s.prefix(2)), s.dropFirst(2).first == ":" { return h }
            let digits = s.suffix(8) // try HH:mm:ss at end
            if digits.count >= 2, let h = Int(digits.prefix(2)) { return h }
            // Fallback: search for "T" and then take next 2
            if let tIdx = s.firstIndex(of: "T") {
                let next = s.index(after: tIdx)
                let end = s.index(next, offsetBy: min(2, s.distance(from: next, to: s.endIndex)))
                let hh = String(s[next..<end])
                if let h = Int(hh) { return h }
            }
            return nil
        }

        for row in rows {
            for ticket in row.guest_checks where ticket.cancelFlag == false {
                if let h = parseHour(from: ticket.clsdLcl), h >= 0 && h <= 23 {
                    buckets[h, default: 0] += ticket.chkTtl
                }
            }
        }

        let points = (0...23).map { HourlyPoint(hour: $0, revenue: buckets[$0] ?? 0) }
        return points
    }


    /// Full-day revenue for a date, optionally for a single location.
    func fetchFullDayRevenue(date: Date, configurationId: String, userId: UUID, locRef: String? = nil) async throws -> Double {
        // CONTROLLO FLAG: Device Memory vs Supabase
        let useDeviceMemory = DeviceMemoryManager.isDeviceMemoryOnlyEnabled(for: userId)
        
        if useDeviceMemory {
            // Leggi da memoria del device
            return try await fetchFullDayRevenueFromMemory(date: date, configurationId: configurationId, locRef: locRef)
        } else {
            // Leggi da Supabase (codice esistente)
            return try await fetchFullDayRevenueFromSupabase(date: date, configurationId: configurationId, locRef: locRef)
        }
    }
    
    private func fetchFullDayRevenueFromSupabase(date: Date, configurationId: String, locRef: String? = nil) async throws -> Double {
        struct ViewRow: Decodable {
            let loc_ref: String
            let total_sales: Double
        }
        
        let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"
        let day = df.string(from: date)
        
        var query = client
            .from("daily_sales_cache_bylocref_view")
            .select("loc_ref, total_sales")
            .eq("configuration_id", value: configurationId)
            .eq("business_date", value: day)
        
        if let locRef, !locRef.isEmpty {
            query = query.eq("loc_ref", value: locRef)
        }
        
        let rows: [ViewRow] = try await query.execute().value
        
        if let locRef, !locRef.isEmpty {
            return rows.first?.total_sales ?? 0
        } else {
            return rows.reduce(0.0) { $0 + $1.total_sales }
        }
    }
    
    private func fetchFullDayRevenueFromMemory(date: Date, configurationId: String, locRef: String? = nil) async throws -> Double {
        guard let configUUID = UUID(uuidString: configurationId) else { 
            throw NSError(domain: "TicketService", code: 0, userInfo: [NSLocalizedDescriptionKey: "Invalid configuration id"]) 
        }
        
        // Ottieni org_identifier dalla configurazione
        let orgIdentifier = try await getOrgIdentifier(for: configUUID)
        
        return DeviceMemoryManager.shared.fetchFullDayRevenue(
            org: orgIdentifier,
            date: date,
            configId: configUUID,
            locRef: locRef
        )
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
            throw NSError(domain: "TicketService", code: 0, userInfo: [NSLocalizedDescriptionKey: "Configuration not found"])
        }
        
        return config.org_identifier
    }

    struct OrderTypeMappingRow: Decodable { let order_type_num: Int; let order_type_group: String }
    func fetchOrderTypeMappings(configurationId: String) async throws -> [Int: String] {
        let rows: [OrderTypeMappingRow] = try await client
            .from("order_type_mappings")
            .select("order_type_num, order_type_group")
            .eq("configuration_id", value: configurationId)
            .execute()
            .value
        var map: [Int:String] = [:]
        for r in rows { map[r.order_type_num] = r.order_type_group }
        return map
    }

    struct JournalLogResponseSimple {
        let raw: [String: Any]
        var journalTexts: [String] {
            guard let rvc = raw["revenueCenters"] as? [[String: Any]] else { return [] }
            var out: [String] = []
            for rc in rvc { for log in (rc["logDetails"] as? [[String: Any]] ?? []) { if let t = log["journalTxt"] as? String { out.append(t) } } }
            return out
        }
    }

    func fetchReceiptJournal(configurationId: String, locRef: String, date: Date, guestCheckId: Int) async throws -> JournalLogResponseSimple {
        let cfg = try await loadConfig(configurationId)
        let token = try await loadToken(configurationId)
        let base = cfg.base_url.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let org = cfg.org_identifier.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(base)/bi/v1/\(org)/getPOSJournalLogDetails") else { throw NSError(domain: "Tickets", code: 0, userInfo: [NSLocalizedDescriptionKey: "URL non valida"]) }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"
        let body: [String: Any] = [
            "applicationName": cfg.org_identifier,
            "busDt": df.string(from: date),
            "locRef": locRef,
            "searchCriteria": "where (equals(revenueCenters.logDetails.guestCheckId, \(guestCheckId)))"
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await urlSession.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? -1
        guard status == 200 else { throw NSError(domain: "Tickets", code: status, userInfo: [NSLocalizedDescriptionKey: "Errore ricevuta (\(status))"]) }
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        return JournalLogResponseSimple(raw: json)
    }
    #endif
}
