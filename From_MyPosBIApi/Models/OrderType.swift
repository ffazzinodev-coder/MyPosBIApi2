import Foundation

struct OrderType: Identifiable, Codable, Equatable, Hashable {
    let id: UUID
    let configurationId: UUID
    let orderTypeNum: Int
    let orderTypeName: String
    let createdAt: Date
    let updatedAt: Date
    
    init(id: UUID = UUID(), 
         configurationId: UUID, 
         orderTypeNum: Int, 
         orderTypeName: String, 
         createdAt: Date = Date(), 
         updatedAt: Date = Date()) {
        self.id = id
        self.configurationId = configurationId
        self.orderTypeNum = orderTypeNum
        self.orderTypeName = orderTypeName
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
    
    enum CodingKeys: String, CodingKey {
        case id
        case configurationId = "configuration_id"
        case orderTypeNum = "order_type_num"
        case orderTypeName = "order_type_name"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

// MARK: - API Response Models

struct OrderTypeDimensionsResponse: Codable {
    let locRef: String
    let curUTC: String
    let orderTypes: [OrderTypeItem]
}

struct OrderTypeItem: Codable {
    let num: Int
    let name: String
}
