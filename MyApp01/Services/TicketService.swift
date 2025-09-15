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

    func fetchLocationsAndTotals(date: Date, configurationId: String) async throws -> [TopLocation] {
        struct ApiResponse: Decodable {
            struct DailyTotal: Decodable {
                let locRef: String
                let salesAmount: Double
                let ticketCount: Int
                let locationName: String
            }
            let dailyTotals: [DailyTotal]
        }
        struct Row: Decodable { let api_response: ApiResponse }

        let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"
        let day = df.string(from: date)
        let rows: [Row] = try await client
            .from("daily_sales_cache_bylocref")
            .select("api_response")
            .eq("configuration_id", value: configurationId)
            .eq("business_date", value: day)
            .limit(1)
            .execute()
            .value
        guard let api = rows.first?.api_response else { return [] }
        return api.dailyTotals
            .sorted(by: { $0.salesAmount > $1.salesAmount })
            .map { TopLocation(code: $0.locRef, name: $0.locationName, revenue: $0.salesAmount, orders: $0.ticketCount) }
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
