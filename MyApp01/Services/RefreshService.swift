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
  private lazy var urlSession: URLSession = {
    let cfg = URLSessionConfiguration.ephemeral
    cfg.timeoutIntervalForRequest = 120
    cfg.timeoutIntervalForResource = 300
    cfg.waitsForConnectivity = true
    cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
    // Increase parallel connections for many locations
    cfg.httpMaximumConnectionsPerHost = 32
    return URLSession(configuration: cfg)
  }()

  struct FullConfiguration: Decodable {
    let id: UUID
    let configuration_name: String
    let base_url: String
    let auth_url: String
    let client_id: String
    let org_identifier: String
    let batch_size: Int?
    let default_loc_ref: String?
    let loc_ref_blacklist: [String]?
  }

  struct TokenRow: Decodable {
    let id: UUID
    let configuration_id: UUID
    let access_token: String
    let refresh_token: String?
    let expires_at: String?
    let user_id: String?
  }

  struct GuestCheck: Decodable {
    let guestCheckId: Int
    let chkNum: Int?
    let chkTtl: Double
    let clsdFlag: Bool?
    let clsdLcl: String?
    let opnLcl: String?
    let otNum: Int?
    let cancelFlag: Bool
  }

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
    
    // CONTROLLO FLAG: Device Memory vs Supabase
    let useDeviceMemory = DeviceMemoryManager.isDeviceMemoryOnlyEnabled(for: userId)
    print("🔄 [REFRESH] Using \(useDeviceMemory ? "DEVICE MEMORY" : "SUPABASE") for data storage")
    
    // Preload curUTC (da memoria del device o da Supabase)
    let curUTCMap: [String: String]
    if useDeviceMemory {
      curUTCMap = DeviceMemoryManager.shared.loadCurUTCMap(org: cfg.org_identifier, date: date, configId: cfg.id, locRefs: locRefs)
    } else {
      curUTCMap = try await self.loadCurUTCMap(org: cfg.org_identifier, date: date, configId: cfg.id, locRefs: locRefs)
    }
    var aggregate: [String: (sales: Double, tickets: Int, name: String)] = [:]

    // Legacy/Oracle mode: TaskGroup over all locations (no batches)
    var oracleResults: [(locRef: String, checks: [GuestCheck], curUTC: String, name: String)] = []
    var results: [(String, Result<(checks: [GuestCheck], curUTC: String, name: String), Error>)] = []
    
    await withTaskGroup(of: (String, Result<(checks: [GuestCheck], curUTC: String, name: String), Error>).self) { group in
      for lr in locRefs {
          group.addTask { [cfg, token, curUTCMap] in
            let changedSinceUTC = curUTCMap[lr]
            do {
              let (checks, curUTC) = try await self.fetchGuestChecksWithRetry(configuration: cfg, token: token, locRef: lr, date: date, changedSinceUTC: changedSinceUTC)
              return (lr, .success((checks: checks, curUTC: curUTC, name: self.locationNames[lr] ?? lr)))
            } catch {
              print("⚠️ [REFRESH] getGuestChecks failed for \(lr): \(error.localizedDescription)")
              return (lr, .failure(error))
            }
          }
      }
      var completedInGroup = 0
      for await result in group {
        results.append(result)
        completedInGroup += 1
        await MainActor.run { progress?(completedInGroup, locRefs.count, nil) }
      }
    }
    
    // Notify UI: processing Oracle results
    await MainActor.run {
      progress?(locRefs.count, locRefs.count, LocationProgress(locRef: "__PROCESSING__", name: "Elaborazione dati...", sales: 0, tickets: 0))
    }
    
    // Process results sequentially to avoid concurrency issues
    for (lr, result) in results {
      switch result {
      case .success(let payload):
        let checks = payload.checks
        let curUTC = payload.curUTC
        let name = payload.name
        // For immediate KPIs, use delta-only; merge will be done before persistence
        let valid = checks.filter { $0.cancelFlag == false }
        let sales = valid.reduce(0.0) { $0 + $1.chkTtl }
        let tickets = valid.count
        
        if let prev = aggregate[lr] {
          aggregate[lr] = (sales: prev.sales + sales, tickets: prev.tickets + tickets, name: name)
        } else {
          aggregate[lr] = (sales: sales, tickets: tickets, name: name)
        }
        
        oracleResults.append((lr, checks, curUTC, name))
      case .failure:
        break
      }
    }

    // Phase 2: persist data (to memory or Supabase) after all Oracle calls complete
    // Build upserts by merging with existing cache only for locations that changed
    let changedLocs = Array(Set(oracleResults.map { $0.locRef }))
    
    // Notify UI: loading existing cache (this can be slow)
    await MainActor.run {
      progress?(locRefs.count, locRefs.count, LocationProgress(locRef: "__LOADING_CACHE__", name: "Caricamento cache esistente...", sales: 0, tickets: 0))
    }
    
    // Carica cache esistente (da memoria del device o da Supabase)
    var existingMap: [String: [GuestCheck]]
    if useDeviceMemory {
      let (_, checksMap) = DeviceMemoryManager.shared.loadExistingCache(org: cfg.org_identifier, date: date, configId: cfg.id, locRefs: changedLocs)
      existingMap = checksMap
    } else {
      existingMap = try await self.loadExistingChecksMap(org: cfg.org_identifier, date: date, configId: cfg.id, locRefs: changedLocs)
    }
    var allUpserts: [CacheInsert] = []
    var finalAggregateForUI: [String:(sales: Double, tickets: Int, name: String)] = [:]
    
    // Notify UI: merging data
    await MainActor.run {
      progress?(locRefs.count, locRefs.count, LocationProgress(locRef: "__MERGING__", name: "Unione dati esistenti...", sales: 0, tickets: 0))
    }
    
    for item in oracleResults {
      var existing = existingMap[item.locRef] ?? []
      // Safety net: if batch read missed this locRef, try single-read before overwriting
      if existing.isEmpty {
        if let single = try await self.loadGuestChecksCache(org: cfg.org_identifier, locRef: item.locRef, date: date, configId: cfg.id)?.checks {
          existing = single
          existingMap[item.locRef] = single
        }
      }
      let existingIds = Set(existing.map { $0.guestCheckId })
      // Only consider checks with positive amount
      let newOnes = item.checks.filter { !existingIds.contains($0.guestCheckId) && $0.chkTtl > 0 }
      var merged = existing + newOnes
      // Remove any zero-amount checks that might be in the previous cache
      merged.removeAll { $0.chkTtl <= 0 }
      
      // Calculate complete totals for this location (existing + new)
      let validMerged = merged.filter { $0.cancelFlag == false }
      let totalSales = validMerged.reduce(0.0) { $0 + $1.chkTtl }
      let totalTickets = validMerged.count
      finalAggregateForUI[item.locRef] = (sales: totalSales, tickets: totalTickets, name: item.name)
      
      // Skip writing empty JSON to reduce DB churn and size
      if merged.isEmpty { continue }
      allUpserts.append(CacheInsert(
        org_identifier: cfg.org_identifier,
        loc_ref: item.locRef,
        bus_dt: Self.busDateString(date),
        cur_utc: Self.normalizeUTC(item.curUTC),
        guest_checks: merged.map { TicketRow(
          guestCheckId: $0.guestCheckId,
          chkNum: $0.chkNum,
          chkTtl: $0.chkTtl,
          clsdFlag: $0.clsdFlag,
          clsdLcl: $0.clsdLcl,
          opnLcl: $0.opnLcl,
          otNum: $0.otNum,
          cancelFlag: $0.cancelFlag
        ) },
        updated_at: Self.nowISO8601(),
        configuration_id: cfg.id.uuidString
      ))
    }
    
    // Merge with existing aggregate for locations that weren't changed
    await MainActor.run {
      progress?(locRefs.count, locRefs.count, LocationProgress(locRef: "__FINALIZING__", name: "Finalizzazione aggregati...", sales: 0, tickets: 0))
    }
    
    // Carica aggregato esistente (da memoria del device o da Supabase)
    let existingAgg: [String: (sales: Double, tickets: Int, name: String)]
    if useDeviceMemory {
      existingAgg = DeviceMemoryManager.shared.loadExistingAggregate(org: cfg.org_identifier, date: date, configId: cfg.id)
    } else {
      existingAgg = try await loadExistingAggregate(org: cfg.org_identifier, date: date, configId: cfg.id)
    }
    
    var completeAggregate = existingAgg
    for (k, v) in finalAggregateForUI {
      completeAggregate[k] = v
    }
    
    // 🆕 EARLY UI UPDATE: Send complete data to UI before DB write
    await MainActor.run {
      progress?(locRefs.count, locRefs.count, LocationProgress(locRef: "__UI_UPDATE__", name: "UI_UPDATE", sales: 0, tickets: 0))
    }
    
    // Send individual location data to update UI immediately
    for (locRef, data) in completeAggregate {
      await MainActor.run {
        progress?(locRefs.count, locRefs.count, LocationProgress(locRef: locRef, name: data.name, sales: data.sales, tickets: data.tickets))
      }
    }
    
    // Persist data (to memory or Supabase)
    if useDeviceMemory {
      // Salva in memoria del device
      await MainActor.run {
        progress?(locRefs.count, locRefs.count, LocationProgress(locRef: "__MEMORY_SAVE__", name: "Salvataggio in memoria...", sales: 0, tickets: 0))
      }
      
      var newCurUTCMap: [String: String] = [:]
      var newGuestChecksMap: [String: [GuestCheck]] = [:]
      
      for item in oracleResults {
        newCurUTCMap[item.locRef] = item.curUTC
        newGuestChecksMap[item.locRef] = item.checks
      }
      
      DeviceMemoryManager.shared.saveCache(
        org: cfg.org_identifier,
        date: date,
        configId: cfg.id,
        curUTCMap: newCurUTCMap,
        guestChecksMap: newGuestChecksMap,
        aggregateMap: completeAggregate
      )
      print("✅ [REFRESH] Data saved to device memory")
    } else {
      // Salva su Supabase (codice esistente)
      await MainActor.run {
        progress?(locRefs.count, locRefs.count, LocationProgress(locRef: "__DB_WRITE__", name: "DB_WRITE", sales: 0, tickets: 0))
      }
      
      if !allUpserts.isEmpty {
        // Mark UI that DB write phase is starting (already sent an initial sentinel above, keep it)
        let chunks = allUpserts.chunked(into: 25)
        var written = 0
        let total = allUpserts.count
        for (idx, chunk) in chunks.enumerated() {
          // Report attempt start for this chunk so UI switches to writing state immediately
          let chunkLabel = "\(idx+1)/\(chunks.count)"
          await MainActor.run { progress?(written, total, LocationProgress(locRef: "__DB_WRITE_CHUNK_\(idx+1)__", name: chunkLabel, sales: Double(written), tickets: 0)) }
          do {
            print("🔄 [REFRESH] Upserting chunk \(idx+1)/\(chunks.count) items=\(chunk.count)")
            try await self.bulkUpsertGuestChecksCache(entries: chunk)
            written += chunk.count
            await MainActor.run { progress?(written, total, LocationProgress(locRef: "__DB_WRITE_CHUNK_\(idx+1)__", name: chunkLabel, sales: Double(written), tickets: 0)) }
          } catch {
            // Log and continue; still notify UI so it shows progress attempts
            print("❌ [REFRESH] Upsert chunk \(idx+1) failed: \(error.localizedDescription) — continuing with next chunk")
            await MainActor.run { progress?(written, total, LocationProgress(locRef: "__DB_WRITE_CHUNK_\(idx+1)__", name: chunkLabel, sales: Double(written), tickets: 0)) }
          }
        }
      }
      // Save final aggregate once (using the complete aggregate we already calculated)
      try await saveAggregate(org: cfg.org_identifier, date: date, configId: cfg.id, aggregate: completeAggregate)
      print("✅ [REFRESH] Data saved to Supabase")
    }
    
    print("✅ [REFRESH] Completed manual refresh. Locations=\(locRefs.count) aggregates=\(completeAggregate.count)")
  }

  // MARK: - Supabase helpers
  private func fetchFullConfiguration(_ id: UUID) async throws -> FullConfiguration {
    let rows: [FullConfiguration] = try await client
      .from("biapi_configurations")
      .select("id, configuration_name, base_url, auth_url, client_id, org_identifier, batch_size, default_loc_ref, loc_ref_blacklist")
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
    let (data, resp) = try await urlSession.data(for: req)
    let status = (resp as? HTTPURLResponse)?.statusCode ?? -1
    print("🔄 [REFRESH] getLocationDimensions status=\(status) bytes=\(data.count)")
    if status != 200 {
      let bodyTxt = String(data: data, encoding: .utf8) ?? "<binary>"
      print("❌ [REFRESH] getLocationDimensions failed: \(bodyTxt)")
      throw NSError(domain: "Refresh", code: status, userInfo: [NSLocalizedDescriptionKey: "Location Dimensions Failed"])
    }
    let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
    let all = (json?["locations"] as? [[String: Any]] ?? [])
    let patterns = (cfg.loc_ref_blacklist ?? []).map { $0.lowercased() }
    var refs: [String] = []
    #if DEBUG
    var excludedLogs: [(String, String, String)] = [] // locRef, name, pattern
    #endif
    for loc in all {
      guard let active = loc["active"] as? Bool, active == true else { continue }
      guard let r = loc["locRef"] as? String else { continue }
      let name = (loc["name"] as? String) ?? r
      if patterns.isEmpty { refs.append(r); locationNames[r] = name; continue }
      let lr = r.lowercased(); let nm = name.lowercased()
      if let hit = patterns.first(where: { lr.contains($0) || nm.contains($0) }) {
        #if DEBUG
        excludedLogs.append((r, name, hit))
        #endif
        continue
      }
      refs.append(r); locationNames[r] = name
    }
    #if DEBUG
    if !patterns.isEmpty {
      print("🔗 [BLACKLIST] Patterns (\(patterns.count)): \(patterns)")
      if !excludedLogs.isEmpty {
        print("🔗 [BLACKLIST] Excluding \(excludedLogs.count) locations:")
        for (i, e) in excludedLogs.prefix(20).enumerated() {
          print("   \(i+1). \(e.0) (\(e.1)) → pattern=\(e.2)")
        }
        if excludedLogs.count > 20 { print("   … (\(excludedLogs.count - 20) more)") }
      } else {
        print("🔗 [BLACKLIST] No locations excluded by blacklist")
      }
    }
    #endif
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
    let (data, resp) = try await urlSession.data(for: req)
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

  private func fetchGuestChecksWithRetry(configuration cfg: FullConfiguration, token: String, locRef: String, date: Date, changedSinceUTC: String?, maxRetries: Int = 2) async throws -> ([GuestCheck], String) {
    var attempt = 0
    var lastError: Error?
    while attempt <= maxRetries {
      do {
        return try await fetchGuestChecks(configuration: cfg, token: token, locRef: locRef, date: date, changedSinceUTC: changedSinceUTC)
      } catch {
        lastError = error
        let ns = error as NSError
        // Retry on network timeouts/transient errors or 5xx
        let shouldRetry: Bool = {
          if ns.domain == NSURLErrorDomain {
            return [NSURLErrorTimedOut, NSURLErrorNetworkConnectionLost, NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost, NSURLErrorDNSLookupFailed].contains(ns.code)
          }
          if ns.domain == "Refresh" { return (500...599).contains(ns.code) }
          return false
        }()
        if attempt < maxRetries && shouldRetry {
          let backoff: Double = 0.5 * pow(2.0, Double(attempt)) // 0.5s, 1.0s, 2.0s ...
          print("↻ [RETRY] getGuestChecks \(locRef) attempt \(attempt+1)/\(maxRetries+1) after \(String(format: "%.1f", backoff))s — error: \(ns.localizedDescription)")
          try? await Task.sleep(nanoseconds: UInt64(backoff * 1_000_000_000))
          attempt += 1
          continue
        } else {
          throw error
        }
      }
    }
    throw lastError ?? NSError(domain: "Refresh", code: -1, userInfo: [NSLocalizedDescriptionKey: "Unknown error in retry wrapper"])
  }

  // MARK: - Supabase cache detail
  private struct TicketRow: Encodable {
    let guestCheckId: Int
    let chkNum: Int?
    let chkTtl: Double
    let clsdFlag: Bool?
    let clsdLcl: String?
    let opnLcl: String?
    let otNum: Int?
    let cancelFlag: Bool
  }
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
      return GuestCheck(
        guestCheckId: id,
        chkNum: d["chkNum"] as? Int,
        chkTtl: ttl,
        clsdFlag: d["clsdFlag"] as? Bool,
        clsdLcl: d["clsdLcl"] as? String,
        opnLcl: d["opnLcl"] as? String,
        otNum: d["otNum"] as? Int,
        cancelFlag: (d["cancelFlag"] as? Bool) ?? false
      )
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
    struct ViewRow: Decodable {
      let loc_ref: String
      let location_name: String
      let total_sales: Double
      let total_tickets: Int
    }
    
    let rows: [ViewRow] = try await client
      .from("daily_sales_cache_bylocref_view")
      .select("loc_ref, location_name, total_sales, total_tickets")
      .eq("org_identifier", value: org)
      .eq("business_date", value: day)
      .eq("configuration_id", value: configId.uuidString)
      .execute()
      .value
    
    var map: [String:(Double, Int, String)] = [:]
    for row in rows {
      map[row.loc_ref] = (row.total_sales, row.total_tickets, row.location_name)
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
