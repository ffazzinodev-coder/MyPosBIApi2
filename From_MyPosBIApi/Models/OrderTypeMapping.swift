import Foundation

struct OrderTypeMapping: Identifiable, Codable, Equatable, Hashable {
    let id: UUID
    let configurationId: UUID
    let orderTypeNum: Int
    let orderTypeName: String
    let orderTypeGroup: String
    let userId: String?
    let createdAt: Date
    let updatedAt: Date
    
    init(id: UUID = UUID(),
         configurationId: UUID,
         orderTypeNum: Int,
         orderTypeName: String,
         orderTypeGroup: String,
         userId: String? = nil,
         createdAt: Date = Date(),
         updatedAt: Date = Date()) {
        self.id = id
        self.configurationId = configurationId
        self.orderTypeNum = orderTypeNum
        self.orderTypeName = orderTypeName
        self.orderTypeGroup = orderTypeGroup
        self.userId = userId
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
    
    enum CodingKeys: String, CodingKey {
        case id
        case configurationId = "configuration_id"
        case orderTypeNum = "order_type_num"
        case orderTypeName = "order_type_name"
        case orderTypeGroup = "order_type_group"
        case userId = "user_id"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

// MARK: - API Response Models

struct OrderTypeMappingResponse: Codable {
    let mappings: [OrderTypeMapping]
}

// MARK: - Helper Extensions

extension OrderTypeMapping {
    /// Get a display name for the mapping
    var displayName: String {
        return "\(orderTypeName) → \(orderTypeGroup)"
    }
    
    /// Check if this mapping is valid
    var isValid: Bool {
        return !orderTypeName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
               !orderTypeGroup.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
