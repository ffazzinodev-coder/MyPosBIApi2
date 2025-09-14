import Foundation
#if canImport(Supabase)
import Supabase
#endif

// Manual refresh pipeline: reuse the same Supabase tables used by the app
// - Reads token from Supabase (biapi_tokens) for the selected configuration
// - Calls Oracle BI API getLocationDimensions and getGuestChecks (Progressive batches)
// - Saves detail into daily_sales_cache_getguestchecks
// - Saves aggregate JSONB into daily_sales_cache_bylocref
final class RefreshService {
  static let shared = RefreshService()
  private init() {}

  #if canImport(Supabase)
  private var client: SupabaseClient { SupabaseManager.shared.client }

  struct FullConfiguration: Decodable {
    let id: UUID
    let configuration_name: String
    let base_url: String
    let auth_url: String
    let client_id: String
    let org_identifier: String
    let batch_size: Int?
    let default_loc_ref: String?
  }

  struct TokenRow: Decodable {
    let id: UUID
    let configuration_id: UUID
    let access_token: String
    let refresh_token: String?
    let expires_at: String?
    let user_id: String?
  }

  struct GuestCheck: Decodable { let guestCheckId: Int; let chkTtl: Double; let cancelFlag: Bool }

  // MARK: Public API
  struct LocationProgress { let locRef: String; let name: String; let sales: Double; let tickets: Int }

  func refresh(date: Date, userId: UUID, configurationId: String, progress: ((Int, Int, LocationProgress?) -> Void)? = nil) async throws {
    guard let cfgUUID = UUID(uuidString: configurationId) else { throw NSError(domain: "Refresh", code: 0, userInfo: [NSLocalizedDescriptionKey: "Invalid configuration id"]) }
    print("🔄 [REFRESH] Start manual refresh for cfg=\(configurationId) date=\(date)")
    let cfg = try await fetchFullConfiguration(cfgUUID)
    print("🔄 [REFRESH] Loaded configuration org=\(cfg.org_identifier) base=\(cfg.base_url)")
    let token = try await fetchToken(for: cfg.id, userId: userId)
    print("🔄 [REFRESH] Token loaded: \(token.isEmpty ? "<empty>" : "<ok>")")

    let locRefs = try await fetchLocationRefs(configuration: cfg, token: token)
    await MainActor.run { progress?(0, locRefs.count, nil) } // inform UI about total locations
    // Preload cache (curUTC + guest_checks) in a single pass (chunked)
    let (curUTCMap, existingAllMap) = try await self.loadExistingCacheForLocs(org: cfg.org_identifier, date: date, configId: cfg.id, locRefs: locRefs)
    var aggregate: [String: (sales: Double, tickets: Int, name: String)] = [:]
    var completed = 0

    // Concurrency control: process in chunks to avoid resource spikes
    let batch = max(1, cfg.batch_size ?? 16)
    var allUpserts: [CacheInsert] = []
    for i in stride(from: 0, to: locRefs.count, by: batch) {
      let bucket = Array(locRefs[i..<min(i + batch, locRefs.count)])
      try await withThrowingTaskGroup(of: (String, [GuestCheck], String, String).self) { group in
        for lr in bucket {
          group.addTask { [cfg, token, curUTCMap] in
            let changedSinceUTC = curUTCMap[lr]
            let (checks, curUTC) = try await self.fetchGuestChecks(configuration: cfg, token: token, locRef: lr, date: date, changedSinceUTC: changedSinceUTC)
            return (lr, checks, curUTC, self.locationNames[lr] ?? lr)
          }
        }
        for try await (lr, checks, curUTC, name) in group {
          let existing = existingAllMap[lr] ?? []
          let existingIds = Set(existing.map { $0.guestCheckId })
          let newOnes = checks.filter { !existingIds.contains($0.guestCheckId) }
          let merged = existing + newOnes
          // Update in-memory structures only (no writes yet)
          let validMerged = merged.filter { $0.cancelFlag == false }
          let mergedSales = validMerged.reduce(0.0) { $0 + $1.chkTtl }
          let mergedTickets = validMerged.count
          aggregate[lr] = (sales: mergedSales, tickets: mergedTickets, name: name)
          // Stage final cache row for later bulk persistence
          allUpserts.append(CacheInsert(
            org_identifier: cfg.org_identifier,
            loc_ref: lr,
            bus_dt: Self.busDateString(date),
            cur_utc: Self.normalizeUTC(curUTC),
            guest_checks: merged.map { TicketRow(guestCheckId: $0.guestCheckId, chkTtl: $0.chkTtl, cancelFlag: $0.cancelFlag) },
            updated_at: Self.nowISO8601(),
            configuration_id: cfg.id.uuidString
          ))
          await MainActor.run {
            completed += 1
            progress?(completed, locRefs.count, LocationProgress(locRef: lr, name: name, sales: mergedSales, tickets: mergedTickets))
          }
        }
      }
    }

    // Phase 2: persist to Supabase after all Oracle calls complete
    if !allUpserts.isEmpty {
      for chunk in allUpserts.chunked(into: 100) {
        try await self.bulkUpsertGuestChecksCache(entries: chunk)
      }
    }
    // Save final aggregate once
    try await saveAggregate(org: cfg.org_identifier, date: date, configId: cfg.id, aggregate: aggregate)
    print("✅ [REFRESH] Completed manual refresh. Locations=\(locRefs.count) aggregates=\(aggregate.count)")
  }

  // MARK: - Supabase helpers
  private func fetchFullConfiguration(_ id: UUID) async throws -> FullConfiguration {
    let rows: [FullConfiguration] = try await client
      .from("biapi_configurations")
      .select("id, configuration_name, base_url, auth_url, client_id, org_identifier, batch_size, default_loc_ref")
      .eq("id", value: id)
      .limit(1)
      .execute()
      .value
    guard let first = rows.first else { throw NSError(domain: "Refresh", code: 0, userInfo: [NSLocalizedDescriptionKey: "Configuration not found"]) }
    return first
  }

  private func fetchToken(for configurationId: UUID, userId: UUID) async throws -> String {
    let rows: [TokenRow] = try await client
      .from("biapi_tokens")
      .select("id, configuration_id, access_token, refresh_token, expires_at, user_id")
      .eq("configuration_id", value: configurationId)
      .order("updated_at", ascending: false)
      .limit(1)
      .execute()
      .value
    guard let token = rows.first?.access_token, !token.isEmpty else { throw NSError(domain: "Refresh", code: 0, userInfo: [NSLocalizedDescriptionKey: "No token found for configuration"]) }
    return token
  }

  // MARK: - Oracle endpoints
  private var locationNames: [String: String] = [:]

  private func apiBaseURL(for cfg: FullConfiguration) -> String {
    let cleanBase = cfg.base_url.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    let cleanOrg = cfg.org_identifier.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    return "\(cleanBase)/bi/v1/\(cleanOrg)"
  }

  private func fetchLocationRefs(configuration cfg: FullConfiguration, token: String) async throws -> [String] {
    let base = apiBaseURL(for: cfg)
    let url = URL(string: "\(base)/getLocationDimensions")!
    var req = URLRequest(url: url)
    req.httpMethod = "POST"
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    let body = ["include": "locations.locRef,locations.name,locations.active,curUTC"]
    req.httpBody = try JSONSerialization.data(withJSONObject: body)
    print("🔄 [REFRESH] Calling getLocationDimensions → \(url.absoluteString)")
    let (data, resp) = try await URLSession.shared.data(for: req)
    let status = (resp as? HTTPURLResponse)?.statusCode ?? -1
    print("🔄 [REFRESH] getLocationDimensions status=\(status) bytes=\(data.count)")
    if status != 200 {
      let bodyTxt = String(data: data, encoding: .utf8) ?? "<binary>"
      print("❌ [REFRESH] getLocationDimensions failed: \(bodyTxt)")
      throw NSError(domain: "Refresh", code: status, userInfo: [NSLocalizedDescriptionKey: "Location Dimensions Failed"])
    }
    let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
    let arr = (json?["locations"] as? [[String: Any]] ?? []).filter { ($0["active"] as? Bool) == true }
    var refs: [String] = []
    for o in arr {
      if let r = o["locRef"] as? String { refs.append(r); locationNames[r] = (o["name"] as? String) ?? r }
    }
    print("🔄 [REFRESH] Active locations fetched: \(refs.count)")
    return refs
  }

  private func fetchGuestChecks(configuration cfg: FullConfiguration, token: String, locRef: String, date: Date, changedSinceUTC: String?) async throws -> ([GuestCheck], String) {
    let base = apiBaseURL(for: cfg)
    let url = URL(string: "\(base)/getGuestChecks")!
    var req = URLRequest(url: url)
    req.httpMethod = "POST"
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"
    var payload: [String: Any] = [
      "applicationName": cfg.org_identifier,
      "busDt": df.string(from: date),
      "locRef": locRef,
      "include": "curUTC, locRef, guestChecks.guestCheckId,guestChecks.chkNum, guestChecks.opnBusDt, guestChecks.opnLcl, guestChecks.clsdBusDt, guestChecks.clsdLcl, guestChecks.clsdFlag, guestChecks.chkTtl, guestChecks.otNum, guestChecks.cancelFlag"
    ]
    if let changedSinceUTC { payload["changedSinceUTC"] = changedSinceUTC }
    req.httpBody = try JSONSerialization.data(withJSONObject: payload)
    //print("🔄 [REFRESH] getGuestChecks loc=\(locRef) changedSinceUTC=\(changedSinceUTC ?? "<nil>")")
    let (data, resp) = try await URLSession.shared.data(for: req)
    let status = (resp as? HTTPURLResponse)?.statusCode ?? -1
    if status != 200 {
      let bodyTxt = String(data: data, encoding: .utf8) ?? "<binary>"
      print("❌ [REFRESH] getGuestChecks failed for \(locRef) status=\(status): \(bodyTxt)")
      throw NSError(domain: "Refresh", code: status, userInfo: [NSLocalizedDescriptionKey: "getGuestChecks failed"])
    }
    let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
    let curUTC = (json?["curUTC"] as? String) ?? Date().ISO8601Format()
    let checksArr = (json?["guestChecks"] as? [[String: Any]] ?? [])
    let dataChecks = try JSONSerialization.data(withJSONObject: checksArr)
    let checks = (try? JSONDecoder().decode([GuestCheck].self, from: dataChecks)) ?? []
    //print("🔄 [REFRESH] getGuestChecks loc=\(locRef) items=\(checks.count)")
    return (checks, curUTC)
  }

  // MARK: - Supabase cache detail
  private struct TicketRow: Encodable { let guestCheckId: Int; let chkTtl: Double; let cancelFlag: Bool }
  private struct CacheInsert: Encodable {
    let org_identifier: String
    let loc_ref: String
    let bus_dt: String
    let cur_utc: String
    let guest_checks: [TicketRow]
    let updated_at: String
    let configuration_id: String
  }

  private static func nowISO8601() -> String {
    let supFmt = ISO8601DateFormatter(); supFmt.formatOptions = [.withInternetDateTime]
    return supFmt.string(from: Date())
  }
  private static func busDateString(_ date: Date) -> String { let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"; return df.string(from: date) }
  private static func normalizeUTC(_ curUTC: String) -> String { curUTC.hasSuffix("+00:00") ? curUTC : curUTC+"+00:00" }

  private func bulkUpsertGuestChecksCache(entries: [CacheInsert]) async throws {
    _ = try await client
      .from("daily_sales_cache_getguestchecks")
      .upsert(entries, onConflict: "org_identifier,loc_ref,bus_dt,configuration_id")
      .execute()
  }

  private func loadGuestChecksCache(org: String, locRef: String, date: Date, configId: UUID) async throws -> (curUTC: String, checks: [GuestCheck])? {
    let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"; let busDt = df.string(from: date)
    let resp = try await client
      .from("daily_sales_cache_getguestchecks")
      .select()
      .eq("org_identifier", value: org)
      .eq("loc_ref", value: locRef)
      .eq("bus_dt", value: busDt)
      .eq("configuration_id", value: configId.uuidString)
      .limit(1)
      .execute()
    guard let arr = try JSONSerialization.jsonObject(with: resp.data) as? [[String: Any]], let row = arr.first else { return nil }
    let curUTC = row["cur_utc"] as? String ?? ""
    let checks = (row["guest_checks"] as? [[String: Any]] ?? []).compactMap { d -> GuestCheck? in
      guard let id = d["guestCheckId"] as? Int, let ttl = d["chkTtl"] as? Double else { return nil }
      let cancel = d["cancelFlag"] as? Bool ?? false
      return GuestCheck(guestCheckId: id, chkTtl: ttl, cancelFlag: cancel)
    }
    return (curUTC: curUTC.replacingOccurrences(of: "+00:00", with: ""), checks: checks)
  }

  private func loadExistingChecksMap(org: String, date: Date, configId: UUID, locRefs: [String]) async throws -> [String: [GuestCheck]] {
    if locRefs.isEmpty { return [:] }
    let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"; let busDt = df.string(from: date)
    let resp = try await client
      .from("daily_sales_cache_getguestchecks")
      .select("loc_ref,guest_checks")
      .eq("org_identifier", value: org)
      .eq("bus_dt", value: busDt)
      .eq("configuration_id", value: configId.uuidString)
      .in("loc_ref", values: locRefs)
      .execute()
    guard let arr = try JSONSerialization.jsonObject(with: resp.data) as? [[String: Any]] else { return [:] }
    var map: [String: [GuestCheck]] = [:]
    for row in arr {
      guard let lr = row["loc_ref"] as? String else { continue }
      let checksArr = (row["guest_checks"] as? [[String: Any]] ?? [])
      let dataChecks = try JSONSerialization.data(withJSONObject: checksArr)
      let checks = (try? JSONDecoder().decode([GuestCheck].self, from: dataChecks)) ?? []
      map[lr] = checks
    }
    return map
  }

  private func loadCurUTCMap(org: String, date: Date, configId: UUID, locRefs: [String]) async throws -> [String: String] {
    // Deprecated: replaced by loadExistingCacheForLocs
    let (curUTC, _) = try await loadExistingCacheForLocs(org: org, date: date, configId: configId, locRefs: locRefs)
    return curUTC
  }

  private func loadExistingAggregate(org: String, date: Date, configId: UUID) async throws -> [String:(sales: Double, tickets: Int, name: String)] {
    let day = Self.busDateString(date)
    let resp = try await client
      .from("daily_sales_cache_bylocref")
      .select("api_response")
      .eq("org_identifier", value: org)
      .eq("business_date", value: day)
      .eq("configuration_id", value: configId.uuidString)
      .limit(1)
      .execute()
    guard let arr = try JSONSerialization.jsonObject(with: resp.data) as? [[String: Any]], let row = arr.first, let api = row["api_response"] as? [String: Any], let dts = api["dailyTotals"] as? [[String: Any]] else { return [:] }
    var map: [String:(Double, Int, String)] = [:]
    for d in dts {
      if let lr = d["locRef"] as? String, let s = d["salesAmount"] as? Double, let t = d["ticketCount"] as? Int, let nm = d["locationName"] as? String { map[lr] = (s,t,nm) }
    }
    print("🔄 [REFRESH] Loaded existing aggregate for \(map.count) locations")
    return map
  }

  // Single round-trip: load curUTC + guest_checks for many locRefs (chunked)
  private func loadExistingCacheForLocs(org: String, date: Date, configId: UUID, locRefs: [String]) async throws -> ([String: String], [String: [GuestCheck]]) {
    if locRefs.isEmpty { return ([:], [:]) }
    let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"; let busDt = df.string(from: date)
    var curUTCMap: [String: String] = [:]
    var checksMap: [String: [GuestCheck]] = [:]
    for chunk in locRefs.chunked(into: 200) {
      let resp = try await client
        .from("daily_sales_cache_getguestchecks")
        .select("loc_ref,cur_utc,guest_checks")
        .eq("org_identifier", value: org)
        .eq("bus_dt", value: busDt)
        .eq("configuration_id", value: configId.uuidString)
        .in("loc_ref", values: chunk)
        .execute()
      guard let arr = try JSONSerialization.jsonObject(with: resp.data) as? [[String: Any]] else { continue }
      for row in arr {
        guard let lr = row["loc_ref"] as? String else { continue }
        if let utc = row["cur_utc"] as? String { curUTCMap[lr] = utc.replacingOccurrences(of: "+00:00", with: "") }
        let checksArr = (row["guest_checks"] as? [[String: Any]] ?? [])
        let dataChecks = try JSONSerialization.data(withJSONObject: checksArr)
        let checks = (try? JSONDecoder().decode([GuestCheck].self, from: dataChecks)) ?? []
        checksMap[lr] = checks
      }
    }
    print("🔄 [REFRESH] Preloaded curUTC for \(curUTCMap.count)/\(locRefs.count) locations (single-pass)")
    return (curUTCMap, checksMap)
  }

  // MARK: - Supabase aggregate JSONB
  private func saveAggregate(org: String, date: Date, configId: UUID, aggregate: [String:(sales: Double, tickets: Int, name: String)]) async throws {
    let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"; let day = df.string(from: date)
    struct DailyTotal: Encodable { let locRef: String; let salesAmount: Double; let ticketCount: Int; let locationName: String }
    struct ApiResponse: Encodable { let totalSales: Double; let totalTickets: Int; let dailyTotals: [DailyTotal] }
    struct Insert: Encodable {
      let org_identifier: String
      let business_date: String
      let configuration_id: String
      let api_response: ApiResponse
    }
    let totals = aggregate.map { DailyTotal(locRef: $0.key, salesAmount: $0.value.sales, ticketCount: $0.value.tickets, locationName: $0.value.name) }
    let response = ApiResponse(totalSales: aggregate.values.reduce(0.0) { $0 + $1.sales }, totalTickets: aggregate.values.reduce(0) { $0 + $1.tickets }, dailyTotals: totals)
    let payload = Insert(org_identifier: org, business_date: day, configuration_id: configId.uuidString, api_response: response)
    _ = try await client
      .from("daily_sales_cache_bylocref")
      .upsert(payload, onConflict: "org_identifier,business_date,configuration_id")
      .execute()
  }
  
  #endif
}

// MARK: - Utilities
private extension Array {
  func chunked(into size: Int) -> [[Element]] {
    guard size > 0 else { return [self] }
    var result: [[Element]] = []
    var i = 0
    while i < self.count {
      let j = Swift.min(i + size, self.count)
      result.append(Array(self[i..<j]))
      i = j
    }
    return result
  }
}
