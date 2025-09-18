import Foundation
import Supabase

/// Response structure for location dimensions API
struct LocationDimensionsResponse {
    let curUTC: String
    let locations: [[String: Any]]
}

/// Service for managing BI API locations
@MainActor
class LocationService: ObservableObject {
    @Published var locations: [ConfigurationLocationData] = []
    @Published var isLoading = false
    @Published var isGenerating = false
    @Published var errorMessage: String?
    
    private let supabase = SupabaseConfig.createClient()
    
    private let tokenService = BIAPITokenService()
    private let emptyLocationAnalysisService = EmptyLocationAnalysisService()
    
    // MARK: - API Operations
    
    /// Call the getLocationDimensions API endpoint
    private func callGetLocationDimensions(
        configuration: BIAPIConfiguration,
        token: BIAPIToken
    ) async throws -> LocationDimensionsResponse {
        
        let url = URL(string: "\(configuration.fullAPIBaseURL)/getLocationDimensions")!
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token.accessToken)", forHTTPHeaderField: "Authorization")
        
        // Payload for getLocationDimensions with include parameter
        let locationPayload: [String: String] = [
            "include": "locations.locRef,locations.name,locations.active,curUTC"
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: locationPayload)
        
        // Log completo della chiamata API
        print("🔄 [LOCATION_API] === API CALL DETAILS ===")
        print("🔄 [LOCATION_API] URL: \(url)")
        print("🔄 [LOCATION_API] Method: POST")
        print("🔄 [LOCATION_API] Token being used: \(token.accessToken)")
        print("🔄 [LOCATION_API] Headers:")
        if let headers = request.allHTTPHeaderFields {
            for (key, value) in headers {
                if key == "Authorization" {
                    print("🔄 [LOCATION_API]   \(key): Bearer [TOKEN_HIDDEN]")
                } else {
                    print("🔄 [LOCATION_API]   \(key): \(value)")
                }
            }
        }
        print("🔄 [LOCATION_API] Body: \(String(data: request.httpBody ?? Data(), encoding: .utf8) ?? "nil")")
        print("🔄 [LOCATION_API] === END API CALL DETAILS ===")
        
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        
        // Log della risposta
        print("🔄 [LOCATION_API] === API RESPONSE DETAILS ===")
        print("🔄 [LOCATION_API] Status Code: \(httpResponse.statusCode)")
        print("🔄 [LOCATION_API] Response Headers:")
        for (key, value) in httpResponse.allHeaderFields {
            print("🔄 [LOCATION_API]   \(key): \(value)")
        }
        let responseString = String(data: data, encoding: .utf8) ?? "Unable to decode response"
        print("🔄 [LOCATION_API] Response Body: \(responseString)")
        print("🔄 [LOCATION_API] === END API RESPONSE DETAILS ===")
        
        guard httpResponse.statusCode == 200 else {
            let errorMessage = String(data: data, encoding: .utf8) ?? "Unknown error"
            print("❌ [LOCATION_API] API Error: \(errorMessage)")
            throw URLError(.badServerResponse, userInfo: [NSLocalizedDescriptionKey: errorMessage])
        }
        
        // Parse the response
        let jsonResponse = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        
        guard let allLocations = jsonResponse?["locations"] as? [[String: Any]],
              let curUTC = jsonResponse?["curUTC"] as? String else {
            throw URLError(.badServerResponse, userInfo: [NSLocalizedDescriptionKey: "Invalid response format from API"])
        }
        
        // Note: Dynamic blacklist removed in simplified implementation
        let dynamicBlacklist: [String] = []
        
        // Apply static + dynamic blacklist filter  
        let filteredLocations = allLocations.filter { location in
            guard let locRef = location["locRef"] as? String,
                  let name = location["name"] as? String,
                  let active = location["active"] as? Bool, active == true else {
                return false
            }
            
            // Check if this location should be excluded based on static blacklist
            let staticBlacklistExclude = configuration.locRefBlacklist.contains { blacklistItem in
                // Check if locRef contains the blacklist item
                if locRef.localizedCaseInsensitiveContains(blacklistItem) {
                    return true
                }
                // Check if name contains the blacklist item
                if name.localizedCaseInsensitiveContains(blacklistItem) {
                    return true
                }
                return false
            }
            
            // Check if this location should be excluded based on dynamic blacklist
            let dynamicBlacklistExclude = dynamicBlacklist.contains(locRef)
            
            let shouldExclude = staticBlacklistExclude || dynamicBlacklistExclude
            
            if shouldExclude {
                let reason = staticBlacklistExclude ? "static blacklist" : "dynamic blacklist"
                print("🔗 [LOCATION_FETCH] Excluded location \(locRef) (\(name)) due to \(reason)")
            }
            
            return !shouldExclude
        }
        
        print("🔗 [LOCATION_FETCH] Total locations from API: \(allLocations.count)")
        print("🔗 [LOCATION_FETCH] Static blacklist: \(configuration.locRefBlacklist.count) patterns")
        print("🔗 [LOCATION_FETCH] Dynamic blacklist: \(dynamicBlacklist.count) locations (simplified implementation)")
        print("🔗 [LOCATION_FETCH] Locations after combined blacklist filter: \(filteredLocations.count)")
        
        return LocationDimensionsResponse(curUTC: curUTC, locations: filteredLocations)
    }
    
    // MARK: - Utility Methods
    
    /// Find a valid token for the given configuration
    private func findValidTokenForConfiguration(_ configuration: BIAPIConfiguration, tokenService: BIAPITokenService) -> BIAPIToken? {
        for token in tokenService.tokens {
            if token.configurationId == configuration.id && 
               token.isValid && 
               !token.isExpired {
                return token
            }
        }
        return nil
    }
    
    func clearError() {
        errorMessage = nil
    }
    
    // MARK: - Location Generation
    
    /// Generate locations for a configuration by calling the API
    func generateLocations(for configuration: BIAPIConfiguration, tokenService: BIAPITokenService) async -> Bool {
        // Find the correct token for this specific configuration
        guard let validToken = findValidTokenForConfiguration(configuration, tokenService: tokenService) else {
            errorMessage = "No valid token found for this configuration"
            return false
        }
        
        print("🔑 [LOCATION_API] Found valid token for configuration: \(configuration.configurationName)")
        print("🔑 [LOCATION_API] Token configId: \(validToken.configurationId)")
        
        isGenerating = true
        errorMessage = nil
        
        do {
            print("🔗 [LOCATION_GENERATE] Fetching locations from: \(configuration.fullAPIBaseURL)/getLocationDimensions")
            
            // Call the getLocationDimensions API
            let response = try await callGetLocationDimensions(
                configuration: configuration,
                token: validToken
            )
            
            print("🔗 [LOCATION_GENERATE] Response Status: 200")
            print("🔗 [LOCATION_GENERATE] Found \(response.locations.count) locations, curUTC: \(response.curUTC)")
            
            // Save locations to Supabase
            let saveSuccess = await saveLocationsToSupabase(
                configurationId: configuration.id,
                curUTC: response.curUTC,
                locations: response.locations
            )
            
            if saveSuccess {
                print("🔗 [LOCATION_SAVE] Successfully saved \(response.locations.count) locations to Supabase")
                
                // Reload locations from database and ensure UI update
                await loadLocations(for: configuration.id)
                
                print("🔗 [LOCATION_LOAD] Loaded \(locations.count) locations from Supabase")
                
                // Ensure UI updates on main thread
                await MainActor.run {
                    isGenerating = false
                }
                return true
            } else {
                print("🔗 [LOCATION_SAVE] ❌ Failed to save locations to Supabase")
                errorMessage = "Failed to save locations to database"
                await MainActor.run {
                    isGenerating = false
                }
                return false
            }
            
        } catch {
            print("🔗 [LOCATION_GENERATE] ❌ Error: \(error.localizedDescription)")
            errorMessage = "Failed to generate locations: \(error.localizedDescription)"
            await MainActor.run {
                isGenerating = false
            }
            return false
        }
    }
    
    /// Save locations to Supabase using the upsert function
    private func saveLocationsToSupabase(configurationId: UUID, curUTC: String, locations: [[String: Any]]) async -> Bool {
        do {
            print("🔄 [LOCATION_SAVE] Deleting existing locations for configuration: \(configurationId)")
            // Delete existing locations for this configuration
            try await deleteLocations(for: configurationId)
            
            print("🔄 [LOCATION_SAVE] Inserting \(locations.count) new locations")
            // Insert new locations
            try await insertLocations(locations, configurationId: configurationId, curUTC: curUTC)
            
            print("✅ [LOCATION_SAVE] Successfully saved \(locations.count) locations to Supabase")
            return true
            
        } catch {
            print("❌ [LOCATION_SAVE] Error saving locations: \(error.localizedDescription)")
            return false
        }
    }
    
    /// Delete all locations for a configuration
    private func deleteLocations(for configurationId: UUID) async throws {
        try await supabase
            .from("biapi_configuration_locations")
            .delete()
            .eq("configuration_id", value: configurationId)
            .execute()
    }
    
    /// Insert new locations
    private func insertLocations(_ locations: [[String: Any]], configurationId: UUID, curUTC: String) async throws {
        guard !locations.isEmpty else { return }
        
        // Create a struct for insertion data
        struct LocationInsertData: Codable {
            let configuration_id: String
            let loc_ref: String
            let name: String
            let active: Bool
            let cur_utc: String
        }
        
        let locationData = locations.compactMap { location -> LocationInsertData? in
            guard let locRef = location["locRef"] as? String,
                  let name = location["name"] as? String,
                  let active = location["active"] as? Bool else {
                print("⚠️ [LOCATION_SAVE] Skipping invalid location data: \(location)")
                return nil
            }
            
            return LocationInsertData(
                configuration_id: configurationId.uuidString,
                loc_ref: locRef,
                name: name,
                active: active,
                cur_utc: curUTC
            )
        }
        
        print("🔄 [LOCATION_SAVE] Inserting \(locationData.count) valid locations")
        
        try await supabase
            .from("biapi_configuration_locations")
            .insert(locationData)
            .execute()
    }
    
    /// Load locations from Supabase for a specific configuration
    func loadLocations(for configurationId: UUID) async {
        await MainActor.run {
            isLoading = true
        }
        
        do {
            let locations: [ConfigurationLocationData] = try await supabase
                .from("biapi_configuration_locations")
                .select("""
                    id,
                    configuration_id,
                    loc_ref,
                    name,
                    active,
                    cur_utc,
                    last_updated,
                    created_at
                """)
                .eq("configuration_id", value: configurationId.uuidString)
                .order("name")
                .execute()
                .value
            
            await MainActor.run {
                self.locations = locations
                isLoading = false
            }
            
            print("🔗 [LOCATION_LOAD] Loaded \(locations.count) locations from Supabase")
            
        } catch {
            print("🔗 [LOCATION_LOAD] Error loading locations: \(error)")
            await MainActor.run {
                errorMessage = "Failed to load locations: \(error.localizedDescription)"
                isLoading = false
            }
        }
    }
    
    /// Find a valid token for the given configuration
    private func findValidTokenForConfiguration(_ configuration: BIAPIConfiguration) -> BIAPIToken? {
        for token in tokenService.tokens {
            if token.configurationId == configuration.id && 
               token.isValid && 
               !token.isExpired {
                return token
            }
        }
        return nil
    }
}

// MARK: - Location Data Model

struct ConfigurationLocationData: Codable, Identifiable {
    let id: String
    let configurationId: String
    let locRef: String
    let name: String
    let active: Bool
    let curUtc: String?
    let lastUpdated: String
    let createdAt: String
    
    enum CodingKeys: String, CodingKey {
        case id
        case configurationId = "configuration_id"
        case locRef = "loc_ref"
        case name
        case active
        case curUtc = "cur_utc"
        case lastUpdated = "last_updated"
        case createdAt = "created_at"
    }
}
