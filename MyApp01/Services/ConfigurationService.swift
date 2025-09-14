import Foundation
#if canImport(Supabase)
import Supabase
#endif

struct BiapiConfiguration: Identifiable, Decodable, Equatable {
  let id: String
  let configuration_name: String
  let base_url: String
  let org_identifier: String
  let user_id: String?
  let is_active: Bool?
}

final class ConfigurationService {
  static let shared = ConfigurationService()
  private init() {}

  #if canImport(Supabase)
  private var client: SupabaseClient { SupabaseManager.shared.client }

  func getCurrentUserId() async throws -> UUID {
    // Small retry window because session propagation can be async right after sign-in
    for _ in 0..<10 { // ~1s total (10 * 100ms)
      if let user = client.auth.currentUser {
        #if DEBUG
        print("[ConfigurationService] currentUser id=\(user.id.uuidString)")
        #endif
        return user.id
      }
      try? await Task.sleep(nanoseconds: 100_000_000) // 100ms
    }
    if let user = client.auth.currentUser { return user.id }
    throw NoAuthenticatedUserError()
  }
  struct NoAuthenticatedUserError: Error, LocalizedError { var errorDescription: String? { "Nessun utente autenticato." } }

  func fetchConfigurations(forUserId userId: UUID) async throws -> [BiapiConfiguration] {
    #if DEBUG
    print("[ConfigurationService] Fetching configurations for user=\(userId.uuidString.prefix(8))…")
    #endif
    let rows: [BiapiConfiguration] = try await client
      .schema("public")
      .from("biapi_configurations")
      .select("id, configuration_name, base_url, org_identifier, user_id, is_active")
      .eq("user_id", value: userId)
      .order("configuration_name", ascending: true)
      .execute()
      .value
    #if DEBUG
    print("[ConfigurationService] Found \(rows.count) configurations")
    #endif
    return rows
  }
  #else
  func getCurrentUserId() async throws -> String { throw MissingSupabaseError() }
  func fetchConfigurations(forUserId userId: String) async throws -> [BiapiConfiguration] { throw MissingSupabaseError() }
  struct MissingSupabaseError: Error, LocalizedError { var errorDescription: String? { "SDK Supabase non presente nel target" } }
  #endif
}
