import Foundation
import Supabase

@MainActor
class BIAPIConfigurationService: ObservableObject {
    @Published var configurations: [BIAPIConfiguration] = []
    @Published var activeConfiguration: BIAPIConfiguration?
    @Published var isLoading = false
    @Published var errorMessage: String?
    
    private let supabase = SupabaseConfig.createClient()
    
    /// Load all configurations from Supabase for the current user
    func loadConfigurations(userId: String? = nil) async {
        isLoading = true
        errorMessage = nil
        
        do {
            let baseQuery = supabase
                .from("biapi_configurations")
                .select()
            
            // SECURITY FIX: Always filter by user_id to prevent loading other users' configurations
            guard let userId = userId else {
                print("❌ [CONFIG] No user ID provided - cannot load configurations securely")
                errorMessage = "User ID required to load configurations"
                configurations = []
                activeConfiguration = nil
                isLoading = false
                return
            }
            
            let filteredQuery = baseQuery.eq("user_id", value: userId)
            
            let response: [BIAPIConfiguration] = try await filteredQuery
                .order("updated_at", ascending: false)
                .limit(50) // Limit to 50 configurations to avoid "Message too long" errors
                .execute()
                .value
            
            configurations = response
            
            // Always update active configuration to reflect current state
            let newActiveConfig = configurations.first { $0.isActive }
            if activeConfiguration?.id != newActiveConfig?.id {
                activeConfiguration = newActiveConfig
            }
            
        } catch {
            errorMessage = "Failed to load configurations: \(error.localizedDescription)"
            print("Error loading BIAPI configurations: \(error)")
        }
        
        isLoading = false
    }
    
    /// Save a new configuration to Supabase
    func saveConfiguration(_ configuration: BIAPIConfiguration) async -> Bool {
        isLoading = true
        errorMessage = nil
        
        do {
            // If this configuration is set as active, deactivate others for the same user first
            if configuration.isActive {
                try await deactivateAllConfigurations(for: configuration.userId)
            }
            
            let response: BIAPIConfiguration = try await supabase
                .from("biapi_configurations")
                .insert(configuration)
                .select()
                .single()
                .execute()
                .value
            
            // Add to local array
            configurations.insert(response, at: 0)
            
            // Set as active if it's the active one
            if response.isActive {
                activeConfiguration = response
            }
            
            isLoading = false
            return true
            
        } catch {
            errorMessage = "Failed to save configuration: \(error.localizedDescription)"
            print("Error saving BIAPI configuration: \(error)")
            print("Full error details: \(error)")
            isLoading = false
            return false
        }
    }
    
    /// Update an existing configuration
    func updateConfiguration(_ configuration: BIAPIConfiguration, isActivating: Bool = false) async -> Bool {
        isLoading = true
        errorMessage = nil
        
        do {
            // If this configuration is set as active AND we're activating it (not just updating), deactivate others for the same user first
            if configuration.isActive && isActivating {
                try await deactivateAllConfigurations(for: configuration.userId)
            }
            
            let updatedConfig = BIAPIConfiguration(
                id: configuration.id,
                configurationName: configuration.configurationName,
                baseURL: configuration.baseURL,
                orgIdentifier: configuration.orgIdentifier,
                authURL: configuration.authURL,
                clientId: configuration.clientId,
                clientSecret: configuration.clientSecret,
                isActive: configuration.isActive,
                createdAt: configuration.createdAt,
                userId: configuration.userId,
                oracleUsername: configuration.oracleUsername,
                oraclePassword: configuration.oraclePassword,
                locRefBlacklist: configuration.locRefBlacklist,
                defaultLocRef: configuration.defaultLocRef,
                useQuarterHourForSales: configuration.useQuarterHourForSales
            )
            
            let response: BIAPIConfiguration = try await supabase
                .from("biapi_configurations")
                .update(updatedConfig)
                .eq("id", value: configuration.id)
                .select()
                .single()
                .execute()
                .value
            
            // Update local array
            if let index = configurations.firstIndex(where: { $0.id == configuration.id }) {
                configurations[index] = response
            }
            
            // Update active configuration if needed
            if response.isActive {
                activeConfiguration = response
            } else if activeConfiguration?.id == response.id {
                // Check if there's another active configuration
                activeConfiguration = configurations.first { $0.isActive && $0.id != response.id }
            }
            
            isLoading = false
            return true
            
        } catch {
            errorMessage = "Failed to update configuration: \(error.localizedDescription)"
            print("Error updating BIAPI configuration: \(error)")
            isLoading = false
            return false
        }
    }
    
    /// Delete a configuration and all its related data
    func deleteConfiguration(_ configuration: BIAPIConfiguration) async -> Bool {
        isLoading = true
        errorMessage = nil
        
        do {
            print("🗑️ [CONFIG] Starting deletion of configuration: \(configuration.configurationName)")
            print("🗑️ [CONFIG] Configuration ID: \(configuration.id)")
            
            // Delete all related data first (in order of dependencies)
            
            // 1. Delete daily sales cache
            print("🗑️ [CONFIG] Deleting daily sales cache...")
            try await supabase
                .from("daily_sales_cache_bylocref")
                .delete()
                .eq("configuration_id", value: configuration.id)
                .execute()
            
            // 2. Delete quarter hour cache  
            print("🗑️ [CONFIG] Deleting quarter hour cache...")
            try await supabase
                .from("quarter_hour_cache_by_locref")
                .delete()
                .eq("configuration_id", value: configuration.id)
                .execute()
            
            // 3. Delete configuration locations
            print("🗑️ [CONFIG] Deleting configuration locations...")
            try await supabase
                .from("biapi_configuration_locations")
                .delete()
                .eq("configuration_id", value: configuration.id)
                .execute()
            
            // 4. Delete order type mappings
            print("🗑️ [CONFIG] Deleting order type mappings...")
            try await supabase
                .from("order_type_mappings")
                .delete()
                .eq("configuration_id", value: configuration.id)
                .execute()
            
            // 5. Delete order types
            print("🗑️ [CONFIG] Deleting order types...")
            try await supabase
                .from("order_types")
                .delete()
                .eq("configuration_id", value: configuration.id)
                .execute()
            
            // 6. Delete tokens
            print("🗑️ [CONFIG] Deleting tokens...")
            try await supabase
                .from("biapi_tokens")
                .delete()
                .eq("configuration_id", value: configuration.id)
                .execute()
            
            // 7. Finally delete the configuration itself
            print("🗑️ [CONFIG] Deleting configuration...")
            try await supabase
                .from("biapi_configurations")
                .delete()
                .eq("id", value: configuration.id)
                .execute()
            
            print("🗑️ [CONFIG] ✅ Configuration and all related data deleted successfully")
            
            // Remove from local array
            configurations.removeAll { $0.id == configuration.id }
            
            // Clear active configuration if it was deleted
            if activeConfiguration?.id == configuration.id {
                activeConfiguration = configurations.first { $0.isActive }
            }
            
            isLoading = false
            return true
            
        } catch {
            errorMessage = "Failed to delete configuration: \(error.localizedDescription)"
            print("❌ [CONFIG] Error deleting BIAPI configuration: \(error)")
            isLoading = false
            return false
        }
    }
    
    /// Set a configuration as active
    func setActiveConfiguration(_ configuration: BIAPIConfiguration) async -> Bool {
        print("🔄 [CONFIG] Setting active configuration: \(configuration.configurationName)")
        print("🔄 [CONFIG] Configuration ID: \(configuration.id)")
        
        isLoading = true
        errorMessage = nil
        
        do {
            // Deactivate all configurations for the same user first
            try await deactivateAllConfigurations(for: configuration.userId)
            
            // Activate the selected configuration - preserve all original data
            let activatedConfig = BIAPIConfiguration(
                id: configuration.id,
                configurationName: configuration.configurationName,
                baseURL: configuration.baseURL,
                orgIdentifier: configuration.orgIdentifier,
                authURL: configuration.authURL,
                clientId: configuration.clientId,
                clientSecret: configuration.clientSecret,
                isActive: true,
                createdAt: configuration.createdAt,
                userId: configuration.userId,
                oracleUsername: configuration.oracleUsername,
                oraclePassword: configuration.oraclePassword,
                locRefBlacklist: configuration.locRefBlacklist,
                defaultLocRef: configuration.defaultLocRef,
                useQuarterHourForSales: configuration.useQuarterHourForSales
            )
            
            let response: BIAPIConfiguration = try await supabase
                .from("biapi_configurations")
                .update(activatedConfig)
                .eq("id", value: configuration.id)
                .select()
                .single()
                .execute()
                .value
            
            // Update local arrays
            if let index = configurations.firstIndex(where: { $0.id == configuration.id }) {
                configurations[index] = response
                print("🔄 [CONFIG] Updated configuration at index \(index)")
            } else {
                print("🔄 [CONFIG] ⚠️ Configuration not found in local array")
            }
            
            activeConfiguration = response
            print("🔄 [CONFIG] ✅ Active configuration set successfully: \(response.configurationName)")
            
            isLoading = false
            return true
            
        } catch {
            errorMessage = "Failed to set active configuration: \(error.localizedDescription)"
            print("Error setting active BIAPI configuration: \(error)")
            isLoading = false
            return false
        }
    }
    
    /// Test connectivity to a configuration's API endpoint
    func testConfiguration(_ configuration: BIAPIConfiguration) async -> (success: Bool, message: String) {
        guard configuration.isValid else {
            return (false, "Invalid configuration parameters")
        }
        
        guard let url = URL(string: "\(configuration.fullAPIBaseURL)/getLatestBusDt") else {
            return (false, "Invalid URL format")
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        
        // Test with a dummy location reference
        let testPayload = BIAPIRequest(locRef: "19799")
        
        do {
            let jsonData = try JSONEncoder().encode(testPayload)
            request.httpBody = jsonData
            
            let (_, response) = try await URLSession.shared.data(for: request)
            
            if let httpResponse = response as? HTTPURLResponse {
                if httpResponse.statusCode == 200 {
                    return (true, "Connection successful")
                } else if httpResponse.statusCode == 401 {
                    return (true, "Endpoint reachable (authentication required)")
                } else {
                    return (false, "HTTP \(httpResponse.statusCode)")
                }
            }
            
            return (false, "Invalid response")
            
        } catch {
            if error.localizedDescription.contains("could not connect") {
                return (false, "Cannot reach server")
            } else {
                return (false, "Test failed: \(error.localizedDescription)")
            }
        }
    }
    
    // MARK: - Private Methods
    
    /// Deactivate all configurations for a specific user
    private func deactivateAllConfigurations(for userId: String?) async throws {
        print("🔄 [CONFIG] Deactivating all configurations for user: \(userId ?? "nil")")
        
        let baseQuery = try supabase
            .from("biapi_configurations")
            .update(["is_active": false])
        
        if let userId = userId {
            try await baseQuery.eq("user_id", value: userId).execute()
        } else {
            try await baseQuery.is("user_id", value: nil).execute()
        }
        print("🔄 [CONFIG] ✅ All configurations deactivated for user: \(userId ?? "nil")")
        
        // Update local array - preserve all original data but set isActive to false for this user only
        configurations = configurations.map { config in
            let shouldDeactivate: Bool
            if let userId = userId {
                shouldDeactivate = config.userId == userId
            } else {
                shouldDeactivate = config.userId == nil
            }
            
            return BIAPIConfiguration(
                id: config.id,
                configurationName: config.configurationName,
                baseURL: config.baseURL,
                orgIdentifier: config.orgIdentifier,
                authURL: config.authURL,
                clientId: config.clientId,
                clientSecret: config.clientSecret,
                isActive: shouldDeactivate ? false : config.isActive,
                createdAt: config.createdAt,
                userId: config.userId,
                oracleUsername: config.oracleUsername,
                oraclePassword: config.oraclePassword,
                locRefBlacklist: config.locRefBlacklist,
                defaultLocRef: config.defaultLocRef,
                useQuarterHourForSales: config.useQuarterHourForSales
            )
        }
    }
    
    /// Validate configuration before saving
    func validateConfiguration(_ configuration: BIAPIConfiguration) -> (isValid: Bool, errors: [String]) {
        var errors: [String] = []
        
        if configuration.configurationName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errors.append("Configuration name is required")
        }
        
        if configuration.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errors.append("Base URL is required")
        } else if URL(string: configuration.baseURL) == nil {
            errors.append("Base URL format is invalid")
        }
        
        if configuration.orgIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errors.append("Organization identifier is required")
        }
        
        if configuration.authURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errors.append("Authentication URL is required")
        } else if URL(string: configuration.authURL) == nil {
            errors.append("Authentication URL format is invalid")
        }
        
        if configuration.clientId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errors.append("Client ID is required")
        }
        
        // Check for duplicate configuration names (within same user)
        if configurations.contains(where: { 
            $0.configurationName == configuration.configurationName && 
            $0.id != configuration.id && 
            $0.userId == configuration.userId 
        }) {
            errors.append("Configuration name already exists")
        }
        
        return (errors.isEmpty, errors)
    }
    
    // MARK: - Cleanup Methods
    
    /// Clear all configurations and reset service state (for logout)
    func clearAllConfigurations() {
        print("🧹 [CONFIG_SERVICE] Clearing all configurations and resetting service state")
        configurations.removeAll()
        activeConfiguration = nil
        isLoading = false
        errorMessage = nil
        print("🧹 [CONFIG_SERVICE] ✅ Service state cleared successfully")
    }
}
