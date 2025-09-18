import Foundation
import Supabase

@MainActor
class OrderTypeMappingService: ObservableObject {
    let supabase: SupabaseClient
    
    @Published var mappings: [OrderTypeMapping] = []
    @Published var isLoading = false
    @Published var isSaving = false
    @Published var errorMessage: String?
    
    init(supabase: SupabaseClient) {
        self.supabase = supabase
    }
    
    // MARK: - Database Operations
    
    /// Load order type mappings for a specific configuration
    func loadMappings(for configurationId: UUID) async {
        print("🔄 [ORDER TYPE MAPPINGS] Loading mappings for configuration: \(configurationId)")
        print("🔄 [ORDER TYPE MAPPINGS] Configuration ID as string: \(configurationId.uuidString)")
        isLoading = true
        errorMessage = nil
        
        do {
            print("🔄 [ORDER TYPE MAPPINGS] Executing Supabase query...")
            let response: [OrderTypeMapping] = try await supabase
                .from("order_type_mappings")
                .select()
                .eq("configuration_id", value: configurationId.uuidString.lowercased())
                .order("order_type_name")
                .execute()
                .value
            
            print("✅ [ORDER TYPE MAPPINGS] Loaded \(response.count) mappings from database")
            print("✅ [ORDER TYPE MAPPINGS] Response details:")
            for (index, mapping) in response.enumerated() {
                print("  \(index + 1). \(mapping.orderTypeName) -> \(mapping.orderTypeGroup) (ID: \(mapping.orderTypeNum))")
            }
            
            mappings = response
            print("✅ [ORDER TYPE MAPPINGS] Mappings array updated, count: \(mappings.count)")
        } catch {
            print("❌ [ORDER TYPE MAPPINGS] Error loading mappings: \(error.localizedDescription)")
            print("❌ [ORDER TYPE MAPPINGS] Error details: \(error)")
            errorMessage = "Failed to load mappings: \(error.localizedDescription)"
        }
        
        isLoading = false
        print("🔄 [ORDER TYPE MAPPINGS] Loading completed, isLoading set to false")
    }
    
    /// Save a new mapping
    func saveMapping(_ mapping: OrderTypeMapping) async -> Bool {
        print("🔄 [ORDER TYPE MAPPINGS] Saving new mapping: \(mapping.displayName)")
        isSaving = true
        errorMessage = nil
        
        do {
            // Create a struct for insertion data
            struct OrderTypeMappingInsertData: Codable {
                let configuration_id: String
                let order_type_num: Int
                let order_type_name: String
                let order_type_group: String
                let user_id: String?
            }
            
            let insertData = OrderTypeMappingInsertData(
                configuration_id: mapping.configurationId.uuidString.lowercased(),
                order_type_num: mapping.orderTypeNum,
                order_type_name: mapping.orderTypeName.trimmingCharacters(in: .whitespacesAndNewlines),
                order_type_group: mapping.orderTypeGroup.trimmingCharacters(in: .whitespacesAndNewlines),
                user_id: mapping.userId
            )
            
            try await supabase
                .from("order_type_mappings")
                .insert(insertData)
                .execute()
            
            print("✅ [ORDER TYPE MAPPINGS] Successfully saved mapping")
            
            // Reload mappings
            await loadMappings(for: mapping.configurationId)
            
            isSaving = false
            return true
            
        } catch {
            print("❌ [ORDER TYPE MAPPINGS] Error saving mapping: \(error.localizedDescription)")
            errorMessage = "Failed to save mapping: \(error.localizedDescription)"
            isSaving = false
            return false
        }
    }
    
    /// Update an existing mapping
    func updateMapping(_ mapping: OrderTypeMapping) async -> Bool {
        print("🔄 [ORDER TYPE MAPPINGS] Updating mapping: \(mapping.displayName)")
        isSaving = true
        errorMessage = nil
        
        do {
            // Create a struct for update data
            struct OrderTypeMappingUpdateData: Codable {
                let order_type_num: Int
                let order_type_name: String
                let order_type_group: String
                let updated_at: String
            }
            
            let updateData = OrderTypeMappingUpdateData(
                order_type_num: mapping.orderTypeNum,
                order_type_name: mapping.orderTypeName.trimmingCharacters(in: .whitespacesAndNewlines),
                order_type_group: mapping.orderTypeGroup.trimmingCharacters(in: .whitespacesAndNewlines),
                updated_at: ISO8601DateFormatter().string(from: Date())
            )
            
            try await supabase
                .from("order_type_mappings")
                .update(updateData)
                .eq("id", value: mapping.id)
                .execute()
            
            print("✅ [ORDER TYPE MAPPINGS] Successfully updated mapping")
            
            // Reload mappings
            await loadMappings(for: mapping.configurationId)
            
            isSaving = false
            return true
            
        } catch {
            print("❌ [ORDER TYPE MAPPINGS] Error updating mapping: \(error.localizedDescription)")
            errorMessage = "Failed to update mapping: \(error.localizedDescription)"
            isSaving = false
            return false
        }
    }
    
    /// Delete a mapping
    func deleteMapping(_ mapping: OrderTypeMapping) async -> Bool {
        print("🔄 [ORDER TYPE MAPPINGS] Deleting mapping: \(mapping.displayName)")
        isSaving = true
        errorMessage = nil
        
        do {
            try await supabase
                .from("order_type_mappings")
                .delete()
                .eq("id", value: mapping.id)
                .execute()
            
            print("✅ [ORDER TYPE MAPPINGS] Successfully deleted mapping")
            
            // Reload mappings
            await loadMappings(for: mapping.configurationId)
            
            isSaving = false
            return true
            
        } catch {
            print("❌ [ORDER TYPE MAPPINGS] Error deleting mapping: \(error.localizedDescription)")
            errorMessage = "Failed to delete mapping: \(error.localizedDescription)"
            isSaving = false
            return false
        }
    }
    
    /// Delete all mappings for a configuration
    func deleteAllMappings(for configurationId: UUID) async -> Bool {
        print("🔄 [ORDER TYPE MAPPINGS] Deleting all mappings for configuration: \(configurationId)")
        isSaving = true
        errorMessage = nil
        
        do {
            try await supabase
                .from("order_type_mappings")
                .delete()
                .eq("configuration_id", value: configurationId.uuidString.lowercased())
                .execute()
            
            print("✅ [ORDER TYPE MAPPINGS] Successfully deleted all mappings")
            
            // Reload mappings
            await loadMappings(for: configurationId)
            
            isSaving = false
            return true
            
        } catch {
            print("❌ [ORDER TYPE MAPPINGS] Error deleting all mappings: \(error.localizedDescription)")
            errorMessage = "Failed to delete all mappings: \(error.localizedDescription)"
            isSaving = false
            return false
        }
    }
    
    // MARK: - Utility Methods
    
    /// Get mapping for a specific order type name
    func getMapping(for orderTypeName: String, configurationId: UUID) -> OrderTypeMapping? {
        return mappings.first { 
            $0.configurationId == configurationId && 
            $0.orderTypeName.lowercased() == orderTypeName.lowercased() 
        }
    }
    
    /// Get all unique group names for a configuration
    func getUniqueGroups(for configurationId: UUID) -> [String] {
        let configMappings = mappings.filter { $0.configurationId == configurationId }
        return Array(Set(configMappings.map { $0.orderTypeGroup })).sorted()
    }
    
    /// Check if a mapping exists for an order type
    func hasMapping(for orderTypeName: String, configurationId: UUID) -> Bool {
        return getMapping(for: orderTypeName, configurationId: configurationId) != nil
    }
    
    /// Check if a mapping exists for an order type ID
    func hasMappingForOrderTypeId(_ orderTypeNum: Int, configurationId: UUID) -> Bool {
        return mappings.first { 
            $0.configurationId == configurationId && 
            $0.orderTypeNum == orderTypeNum 
        } != nil
    }
    
    /// Clear error message
    func clearError() {
        errorMessage = nil
    }
    
    /// Clear all mappings from memory (useful when switching configurations)
    func clearMappings() {
        mappings.removeAll()
        errorMessage = nil
        isLoading = false
        isSaving = false
    }
    
    /// Find mappings for a specific org_identifier, excluding a specific configuration
    /// Note: Due to RLS policies, this only returns mappings from configurations owned by the current user
    func findMappingsForOrgIdentifier(_ orgIdentifier: String, excludeConfigurationId: UUID) async -> [OrderTypeMapping] {
        print("🔍 [ORDER_TYPE_MAPPING_SERVICE] Searching for mappings with org_identifier: \(orgIdentifier)")
        print("🔍 [ORDER_TYPE_MAPPING_SERVICE] Excluding configuration: \(excludeConfigurationId.uuidString)")
        print("⚠️ [ORDER_TYPE_MAPPING_SERVICE] Note: RLS policies limit results to user-owned configurations only")
        
        do {
            // Step 1: Find all configuration IDs with the same org_identifier that the user can access
            // Due to RLS policies, this will only return configurations owned by the current user
            struct ConfigurationWithInfo: Codable {
                let id: UUID
                let configuration_name: String
                let user_id: UUID?
            }
            
            let configResponse: [ConfigurationWithInfo] = try await supabase
                .from("biapi_configurations")
                .select("id, configuration_name, user_id")
                .eq("org_identifier", value: orgIdentifier)
                .neq("id", value: excludeConfigurationId.uuidString.lowercased())
                .execute()
                .value
            
            let configIds = configResponse.map { $0.id }
            print("🔍 [ORDER_TYPE_MAPPING_SERVICE] Found \(configIds.count) accessible configurations with org_identifier: \(orgIdentifier)")
            for config in configResponse {
                print("🔍 [ORDER_TYPE_MAPPING_SERVICE] - \(config.configuration_name) (\(config.id.uuidString)) owned by user: \(config.user_id?.uuidString ?? "unknown")")
            }
            
            if configIds.isEmpty {
                print("ℹ️ [ORDER_TYPE_MAPPING_SERVICE] No other accessible configurations found with this org_identifier")
                print("💡 [ORDER_TYPE_MAPPING_SERVICE] Tip: Configurations must be owned by the same user to share mappings")
                return []
            }
            
            // Step 2: Find mappings for those configurations
            print("🔍 [ORDER_TYPE_MAPPING_SERVICE] Querying mappings for accessible configurations...")
            
            // Query mappings for ALL accessible configurations with the same org_identifier
            var allMappings: [OrderTypeMapping] = []
            
            for configId in configIds {
                print("🔍 [ORDER_TYPE_MAPPING_SERVICE] Querying config ID: \(configId.uuidString)")
                
                let response: [OrderTypeMapping] = try await supabase
                    .from("order_type_mappings")
                    .select("*")
                    .eq("configuration_id", value: configId.uuidString.lowercased())
                    .order("order_type_name")
                    .execute()
                    .value
                
                allMappings.append(contentsOf: response)
                print("🔍 [ORDER_TYPE_MAPPING_SERVICE] Found \(response.count) mappings for config \(configId.uuidString)")
            }
            
            print("✅ [ORDER_TYPE_MAPPING_SERVICE] Found \(allMappings.count) suggested mappings total")
            if allMappings.isEmpty {
                print("💡 [ORDER_TYPE_MAPPING_SERVICE] No mappings found - this may be due to RLS policies restricting access")
            }
            return allMappings
        } catch {
            print("❌ [ORDER_TYPE_MAPPING_SERVICE] Error finding suggested mappings: \(error.localizedDescription)")
            print("❌ [ORDER_TYPE_MAPPING_SERVICE] Full error: \(error)")
            if let decodingError = error as? DecodingError {
                print("❌ [ORDER_TYPE_MAPPING_SERVICE] Decoding error details: \(decodingError)")
            }
            return []
        }
    }
    
    /// Copy suggested mappings to a new configuration
    func copyMappings(_ mappingsToCopy: [OrderTypeMapping], toConfigurationId: UUID) async -> Bool {
        print("🔄 [ORDER_TYPE_MAPPING_SERVICE] Copying \(mappingsToCopy.count) mappings to configuration: \(toConfigurationId.uuidString)")
        isSaving = true
        errorMessage = nil
        
        do {
            for mapping in mappingsToCopy {
                let newMapping = OrderTypeMapping(
                    id: UUID(),
                    configurationId: toConfigurationId,
                    orderTypeNum: mapping.orderTypeNum,
                    orderTypeName: mapping.orderTypeName,
                    orderTypeGroup: mapping.orderTypeGroup,
                    createdAt: Date(),
                    updatedAt: Date()
                )
                
                try await supabase
                    .from("order_type_mappings")
                    .insert(newMapping)
                    .execute()
                
                print("✅ [ORDER_TYPE_MAPPING_SERVICE] Copied mapping: \(mapping.orderTypeName) → \(mapping.orderTypeGroup)")
            }
            
            // Reload mappings for the new configuration
            await loadMappings(for: toConfigurationId)
            
            isSaving = false
            return true
            
        } catch {
            print("❌ [ORDER_TYPE_MAPPING_SERVICE] Error copying mappings: \(error.localizedDescription)")
            errorMessage = "Failed to copy mappings: \(error.localizedDescription)"
            isSaving = false
            return false
        }
    }
    
    /// Move mapping from one position to another (for drag & drop)
    func moveMapping(from source: IndexSet, to destination: Int) {
        mappings.move(fromOffsets: source, toOffset: destination)
    }
    
    /// Remove mapping at specific index
    func removeMapping(at offsets: IndexSet) {
        mappings.remove(atOffsets: offsets)
    }
}
