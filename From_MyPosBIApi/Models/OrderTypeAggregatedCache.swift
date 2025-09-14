import Foundation

// MARK: - OrderType Aggregated Cache Models

/// Cache record per OrderType aggregati in Supabase
struct OrderTypeAggregatedCacheRecord: Identifiable, Codable {
    let id: UUID
    let orgIdentifier: String
    let businessDate: Date
    let configurationId: UUID
    let orderTypeName: String
    let orderTypeNum: Int
    let totalSales: Double
    let ticketCount: Int
    let locationBreakdown: [String: Double]
    let dataSource: String
    let createdAt: Date
    let updatedAt: Date
    
    enum CodingKeys: String, CodingKey {
        case id
        case orgIdentifier = "org_identifier"
        case businessDate = "business_date"
        case configurationId = "configuration_id"
        case orderTypeName = "order_type_name"
        case orderTypeNum = "order_type_num"
        case totalSales = "total_sales"
        case ticketCount = "ticket_count"
        case locationBreakdown = "location_breakdown"
        case dataSource = "data_source"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
    
    init(id: UUID = UUID(),
         orgIdentifier: String,
         businessDate: Date,
         configurationId: UUID,
         orderTypeName: String,
         orderTypeNum: Int,
         totalSales: Double,
         ticketCount: Int,
         locationBreakdown: [String: Double],
         dataSource: String = "guest_checks",
         createdAt: Date = Date(),
         updatedAt: Date = Date()) {
        self.id = id
        self.orgIdentifier = orgIdentifier
        self.businessDate = businessDate
        self.configurationId = configurationId
        self.orderTypeName = orderTypeName
        self.orderTypeNum = orderTypeNum
        self.totalSales = totalSales
        self.ticketCount = ticketCount
        self.locationBreakdown = locationBreakdown
        self.dataSource = dataSource
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        
        id = try container.decode(UUID.self, forKey: .id)
        orgIdentifier = try container.decode(String.self, forKey: .orgIdentifier)
        configurationId = try container.decode(UUID.self, forKey: .configurationId)
        orderTypeName = try container.decode(String.self, forKey: .orderTypeName)
        orderTypeNum = try container.decode(Int.self, forKey: .orderTypeNum)
        totalSales = try container.decode(Double.self, forKey: .totalSales)
        ticketCount = try container.decode(Int.self, forKey: .ticketCount)
        dataSource = try container.decode(String.self, forKey: .dataSource)
        
        // Parse business_date con flessibilità
        let businessDateString = try container.decode(String.self, forKey: .businessDate)
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        if let date = dateFormatter.date(from: businessDateString) {
            businessDate = date
        } else if let date = ISO8601DateFormatter().date(from: businessDateString) {
            businessDate = date
        } else {
            throw DecodingError.dataCorruptedError(forKey: .businessDate, in: container, debugDescription: "Invalid date format: \(businessDateString)")
        }
        
        // Parse location_breakdown JSONB
        locationBreakdown = try container.decode([String: Double].self, forKey: .locationBreakdown)
        
        // Parse timestamps con flessibilità
        let createdAtString = try container.decode(String.self, forKey: .createdAt)
        createdAt = parseFlexibleDate(createdAtString) ?? Date()
        
        let updatedAtString = try container.decode(String.self, forKey: .updatedAt)
        updatedAt = parseFlexibleDate(updatedAtString) ?? Date()
    }
    
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        
        try container.encode(id, forKey: .id)
        try container.encode(orgIdentifier, forKey: .orgIdentifier)
        try container.encode(configurationId, forKey: .configurationId)
        try container.encode(orderTypeName, forKey: .orderTypeName)
        try container.encode(orderTypeNum, forKey: .orderTypeNum)
        try container.encode(totalSales, forKey: .totalSales)
        try container.encode(ticketCount, forKey: .ticketCount)
        try container.encode(locationBreakdown, forKey: .locationBreakdown)
        try container.encode(dataSource, forKey: .dataSource)
        
        // Encode business_date as yyyy-MM-dd
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        try container.encode(dateFormatter.string(from: businessDate), forKey: .businessDate)
        
        // Encode timestamps as ISO8601
        try container.encode(ISO8601DateFormatter().string(from: createdAt), forKey: .createdAt)
        try container.encode(ISO8601DateFormatter().string(from: updatedAt), forKey: .updatedAt)
    }
}

// MARK: - Data Source Enum

/// Enum per i tipi di sorgente dati
enum OrderTypeDataSource: String, CaseIterable {
    case guestChecks = "guest_checks"
    case quarterHour = "quarter_hour"
}

// MARK: - Conversion Extensions

extension OrderTypeAggregatedCacheRecord {
    /// Converte in OrderTypeAggregated per compatibilità UI
    func toOrderTypeAggregated() -> OrderTypeAggregated {
        return OrderTypeAggregated(
            orderType: orderTypeName,
            totalSales: totalSales,
            ticketCount: ticketCount,
            locationBreakdown: locationBreakdown
        )
    }
}

extension OrderTypeAggregated {
    /// Converte in cache record (richiede parametri aggiuntivi)
    func toCacheRecord(
        orgIdentifier: String,
        businessDate: Date,
        configurationId: UUID,
        orderTypeNum: Int,
        dataSource: OrderTypeDataSource = .guestChecks
    ) -> OrderTypeAggregatedCacheRecord {
        return OrderTypeAggregatedCacheRecord(
            orgIdentifier: orgIdentifier,
            businessDate: businessDate,
            configurationId: configurationId,
            orderTypeName: orderType,
            orderTypeNum: orderTypeNum,
            totalSales: totalSales,
            ticketCount: ticketCount,
            locationBreakdown: locationBreakdown,
            dataSource: dataSource.rawValue
        )
    }
}