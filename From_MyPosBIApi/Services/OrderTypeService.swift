import Foundation
import Supabase

@MainActor
class OrderTypeService: ObservableObject {
    private let supabase: SupabaseClient
    
    @Published var orderTypes: [OrderType] = []
    @Published var isLoading = false
    @Published var isGenerating = false
    @Published var errorMessage: String?
    
    init(supabase: SupabaseClient) {
        self.supabase = supabase
        self.errorMessage = nil
    }
    
    // MARK: - Database Operations
    
    /// Load order types for a specific configuration
    func loadOrderTypes(for configurationId: UUID) async {
        print("🔄 [ORDER TYPES] Loading order types for configuration: \(configurationId)")
        isLoading = true
        errorMessage = nil
        print("🔄 [ORDER TYPES] Cleared error message")
        
        do {
            let response: [OrderType] = try await supabase
                .from("order_types")
                .select()
                .eq("configuration_id", value: configurationId)
                .order("order_type_num")
                .execute()
                .value
            
            print("✅ [ORDER TYPES] Loaded \(response.count) order types from database")
            orderTypes = response
        } catch {
            print("❌ [ORDER TYPES] Error loading order types: \(error.localizedDescription)")
            errorMessage = "Failed to load order types: \(error.localizedDescription)"
        }
        
        isLoading = false
    }
    
    /// Generate order types for a configuration by calling the API
    func generateOrderTypes(for configuration: BIAPIConfiguration, tokenService: BIAPITokenService) async -> Bool {
        print("🔄 [ORDER TYPES] Starting generateOrderTypes for configuration: \(configuration.configurationName)")
        
        isGenerating = true
        errorMessage = nil
        
        defer {
            isGenerating = false
        }
        
        // Validate configuration has defaultLocRef
        guard let defaultLocRef = configuration.defaultLocRef, !defaultLocRef.isEmpty else {
            print("❌ [ORDER TYPES] No default location reference configured")
            errorMessage = "No default location reference configured. Please set a default LocRef in the configuration."
            return false
        }
        
        // Find valid token for this configuration
        guard let token = findValidTokenForConfiguration(configuration, tokenService: tokenService) else {
            print("❌ [ORDER TYPES] No valid token found for configuration")
            errorMessage = "No valid token found for this configuration. Please create an authentication token first."
            return false
        }
        
        print("✅ [ORDER TYPES] Using token: \(token.id)")
        print("✅ [ORDER TYPES] Using defaultLocRef: \(defaultLocRef)")
        
        do {
            // Call API to get order type dimensions
            print("🔄 [ORDER TYPES] Calling getOrderTypeDimensions API...")
            let response = try await callGetOrderTypeDimensions(
                configuration: configuration,
                token: token,
                locRef: defaultLocRef
            )
            
            print("✅ [ORDER TYPES] API call successful, received \(response.orderTypes.count) order types")
            
            // Convert API response to OrderType objects
            let newOrderTypes = response.orderTypes.map { orderTypeItem in
                OrderType(
                    configurationId: configuration.id,
                    orderTypeNum: orderTypeItem.num,
                    orderTypeName: orderTypeItem.name
                )
            }
            
            print("🔄 [ORDER TYPES] Converted \(newOrderTypes.count) order types for database insertion")
            
            // Delete existing order types for this configuration
            print("🔄 [ORDER TYPES] Deleting existing order types for configuration...")
            try await deleteOrderTypes(for: configuration.id)
            print("✅ [ORDER TYPES] Existing order types deleted")
            
            // Insert new order types
            print("🔄 [ORDER TYPES] Inserting new order types...")
            try await insertOrderTypes(newOrderTypes)
            print("✅ [ORDER TYPES] New order types inserted successfully")
            
            // Reload order types from database
            await loadOrderTypes(for: configuration.id)
            
            print("✅ [ORDER TYPES] Order types generation completed successfully")
            return true
            
        } catch {
            print("❌ [ORDER TYPES] Error generating order types: \(error.localizedDescription)")
            errorMessage = "Failed to generate order types: \(error.localizedDescription)"
            return false
        }
    }

    private func deleteOrderTypes(for configurationId: UUID) async throws {
        try await supabase
            .from("order_types")
            .delete()
            .eq("configuration_id", value: configurationId)
            .execute()
    }
    
    /// Insert new order types
    private func insertOrderTypes(_ orderTypes: [OrderType]) async throws {
        guard !orderTypes.isEmpty else { return }
        
        // Create a struct for insertion data
        struct OrderTypeInsertData: Codable {
            let configuration_id: String
            let order_type_num: Int
            let order_type_name: String
        }
        
        let orderTypeData = orderTypes.map { orderType in
            OrderTypeInsertData(
                configuration_id: orderType.configurationId.uuidString,
                order_type_num: orderType.orderTypeNum,
                order_type_name: orderType.orderTypeName
            )
        }
        
        try await supabase
            .from("order_types")
            .insert(orderTypeData)
            .execute()
    }
    
    // MARK: - API Operations
    
    /// Call the getOrderTypeDimensions API endpoint
    private func callGetOrderTypeDimensions(
        configuration: BIAPIConfiguration,
        token: BIAPIToken,
        locRef: String
    ) async throws -> OrderTypeDimensionsResponse {
        
        let url = URL(string: "\(configuration.fullAPIBaseURL)/getOrderTypeDimensions")!
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token.accessToken)", forHTTPHeaderField: "Authorization")
        
        let requestBody = ["locRef": locRef]
        request.httpBody = try JSONSerialization.data(withJSONObject: requestBody)
        
        // Log completo della chiamata API
        print("🔄 [ORDER TYPES] === API CALL DETAILS ===")
        print("🔄 [ORDER TYPES] URL: \(url)")
        print("🔄 [ORDER TYPES] Method: POST")
        print("🔄 [ORDER TYPES] Token being used: \(token.accessToken)")
        print("🔄 [ORDER TYPES] Headers:")
        if let headers = request.allHTTPHeaderFields {
            for (key, value) in headers {
                if key == "Authorization" {
                    print("🔄 [ORDER TYPES]   \(key): Bearer [TOKEN_HIDDEN]")
                } else {
                    print("🔄 [ORDER TYPES]   \(key): \(value)")
                }
            }
        }
        print("🔄 [ORDER TYPES] Body: \(String(data: request.httpBody ?? Data(), encoding: .utf8) ?? "nil")")
        print("🔄 [ORDER TYPES] === END API CALL DETAILS ===")
        
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        
        // Log della risposta
        print("🔄 [ORDER TYPES] === API RESPONSE DETAILS ===")
        print("🔄 [ORDER TYPES] Status Code: \(httpResponse.statusCode)")
        print("🔄 [ORDER TYPES] Response Headers:")
        for (key, value) in httpResponse.allHeaderFields {
            print("🔄 [ORDER TYPES]   \(key): \(value)")
        }
        let responseString = String(data: data, encoding: .utf8) ?? "Unable to decode response"
        print("🔄 [ORDER TYPES] Response Body: \(responseString)")
        print("🔄 [ORDER TYPES] === END API RESPONSE DETAILS ===")
        
        guard httpResponse.statusCode == 200 else {
            let errorMessage = String(data: data, encoding: .utf8) ?? "Unknown error"
            print("❌ [ORDER TYPES] API Error: \(errorMessage)")
            throw URLError(.badServerResponse, userInfo: [NSLocalizedDescriptionKey: errorMessage])
        }
        
        let decoder = JSONDecoder()
        return try decoder.decode(OrderTypeDimensionsResponse.self, from: data)
    }
    
    // MARK: - Utility Methods
    
    /// Get order type name by number for a configuration
    func getOrderTypeName(for orderTypeNum: Int, configurationId: UUID) -> String? {
        return orderTypes.first { $0.configurationId == configurationId && $0.orderTypeNum == orderTypeNum }?.orderTypeName
    }
    
    /// Get all order types as a dictionary for quick lookup
    func getOrderTypesDictionary(for configurationId: UUID) -> [Int: String] {
        let configOrderTypes = orderTypes.filter { $0.configurationId == configurationId }
        return Dictionary(uniqueKeysWithValues: configOrderTypes.map { ($0.orderTypeNum, $0.orderTypeName) })
    }
    
    /// Clear error message
    func clearError() {
        errorMessage = nil
    }
    
    /// Clear all order types and reset service state (for logout)
    func clearAllOrderTypes() async {
        print("🧹 [ORDER_TYPE_SERVICE] Clearing all order types and resetting service state")
        orderTypes.removeAll()
        isLoading = false
        isGenerating = false
        errorMessage = nil
        print("🧹 [ORDER_TYPE_SERVICE] ✅ Service state cleared successfully")
    }
    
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
}
