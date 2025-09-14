import Foundation

// MARK: - Daily Sales Data Model

struct DailySalesData: Codable, Identifiable {
    let id = UUID()
    let date: Date
    let totalSales: Double
    let locationRef: String?
    
    enum CodingKeys: String, CodingKey {
        case date
        case totalSales = "total_sales"
        case locationRef = "location_ref"
    }
    
    init(date: Date, totalSales: Double, locationRef: String? = nil) {
        self.date = date
        self.totalSales = totalSales
        self.locationRef = locationRef
    }
}

// MARK: - Oracle BIAPI Response Models

/// Response model for getOperationsDailyTotals endpoint
/// The actual Oracle response is directly the DailyTotalData object
typealias OperationsDailyTotalsResponse = DailyTotalData

/// Individual daily total data from Oracle BIAPI
struct DailyTotalData: Codable {
    let businessDate: String
    let locationRef: String
    let netSlsTtl: Double
    let revenueCenters: [RevenueCenter]?
    
    enum CodingKeys: String, CodingKey {
        case businessDate = "busDt"
        case locationRef = "locRef"
        case revenueCenters
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        
        self.businessDate = try container.decode(String.self, forKey: .businessDate)
        self.locationRef = try container.decode(String.self, forKey: .locationRef)
        self.revenueCenters = try container.decodeIfPresent([RevenueCenter].self, forKey: .revenueCenters)
        
        // Calculate total netSlsTtl from revenue centers
        if let revenueCenters = self.revenueCenters, !revenueCenters.isEmpty {
            self.netSlsTtl = revenueCenters.reduce(0) { $0 + $1.netSlsTtl }
        } else {
            self.netSlsTtl = 0.0
        }
    }
    
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(businessDate, forKey: .businessDate)
        try container.encode(locationRef, forKey: .locationRef)
        try container.encodeIfPresent(revenueCenters, forKey: .revenueCenters)
    }
    
    /// Convert to DailySalesData model
    func toDailySalesData() -> DailySalesData? {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        
        guard let date = formatter.date(from: businessDate) else {
            return nil
        }
        
        return DailySalesData(
            date: date,
            totalSales: netSlsTtl,
            locationRef: locationRef
        )
    }
}

/// Revenue center data from Oracle BIAPI (only essential fields)
struct RevenueCenter: Codable {
    let rvcNum: Int?
    let netSlsTtl: Double
    let txblSlsTtl: Double?
    let chkCnt: Int?
    let taxCollTtl: Double?
}

// MARK: - Generic API Models

/// Helper struct to encode/decode Any values for JSONB
struct AnyCodable: Codable {
    let value: Any
    
    init(_ value: Any) {
        self.value = value
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        
        if container.decodeNil() {
            value = NSNull()
        } else if let bool = try? container.decode(Bool.self) {
            value = bool
        } else if let int = try? container.decode(Int.self) {
            value = int
        } else if let double = try? container.decode(Double.self) {
            value = double
        } else if let string = try? container.decode(String.self) {
            value = string
        } else if let array = try? container.decode([AnyCodable].self) {
            value = array.map { $0.value }
        } else if let dictionary = try? container.decode([String: AnyCodable].self) {
            value = dictionary.mapValues { $0.value }
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "AnyCodable cannot decode value")
        }
    }
    
    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        
        switch value {
        case is NSNull:
            try container.encodeNil()
        case let bool as Bool:
            try container.encode(bool)
        case let int as Int:
            try container.encode(int)
        case let double as Double:
            try container.encode(double)
        case let string as String:
            try container.encode(string)
        case let array as [Any]:
            try container.encode(array.map { AnyCodable($0) })
        case let dictionary as [String: Any]:
            try container.encode(dictionary.mapValues { AnyCodable($0) })
        default:
            throw EncodingError.invalidValue(value, EncodingError.Context(codingPath: container.codingPath, debugDescription: "AnyCodable cannot encode value"))
        }
    }
}

/// Generic API error model
struct APIError: Codable, Error {
    let code: String
    let message: String
    let details: String?
    let timestamp: String?
    
    enum CodingKeys: String, CodingKey {
        case code
        case message
        case details
        case timestamp
    }
}

/// API response metadata
struct APIMetadata: Codable {
    let requestId: String?
    let timestamp: String?
    let processingTime: Double?
    let recordCount: Int?
    
    enum CodingKeys: String, CodingKey {
        case requestId = "request_id"
        case timestamp
        case processingTime = "processing_time"
        case recordCount = "record_count"
    }
}

// MARK: - API Request Models

/// Request model for Oracle BIAPI daily totals
struct DailyTotalsRequest: Codable {
    let locationRef: String
    let businessDate: String
    let include: String
    
    enum CodingKeys: String, CodingKey {
        case locationRef = "locRef"
        case businessDate = "busDt"
        case include
    }
    
    init(locationRef: String, businessDate: Date) {
        self.locationRef = locationRef
        
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        self.businessDate = formatter.string(from: businessDate)
        
        // Include only essential fields to reduce response size
        self.include = "locRef,busDt,revenueCenters.rvcNum,revenueCenters.netSlsTtl,revenueCenters.txblSlsTtl,revenueCenters.taxCollTtl,revenueCenters.chkCnt"
    }
}

// MARK: - Daily Sales Cache Model


// MARK: - Daily Sales Cache By Location Reference (JSONB Version)
struct DailySalesCacheByLocRef: Codable, Identifiable {
    let id: UUID
    let orgIdentifier: String
    let businessDate: Date
    let configurationId: UUID
    let apiResponse: [String: Any]
    let createdAt: Date
    let updatedAt: Date
    
    enum CodingKeys: String, CodingKey {
        case id
        case orgIdentifier = "org_identifier"
        case businessDate = "business_date"
        case configurationId = "configuration_id"
        case apiResponse = "api_response"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
    
    init(id: UUID = UUID(), orgIdentifier: String, businessDate: Date, configurationId: UUID, apiResponse: [String: Any], createdAt: Date = Date(), updatedAt: Date = Date()) {
        self.id = id
        self.orgIdentifier = orgIdentifier
        self.businessDate = businessDate
        self.configurationId = configurationId
        self.apiResponse = apiResponse
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        
        id = try container.decode(UUID.self, forKey: .id)
        orgIdentifier = try container.decode(String.self, forKey: .orgIdentifier)
        
        // Handle business_date with flexible date format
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
        
        // Decode configuration_id
        configurationId = try container.decode(UUID.self, forKey: .configurationId)
        
        // Decode JSONB api_response as Data first, then parse
        // This handles both old Base64 encoded Data and new direct JSON objects
        if let jsonData = try? container.decode(Data.self, forKey: .apiResponse) {
            // Old format: Base64 encoded Data
            if let jsonObject = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] {
                apiResponse = jsonObject
            } else {
                throw DecodingError.dataCorruptedError(forKey: .apiResponse, in: container, debugDescription: "Invalid JSON format in Data")
            }
        } else {
            // New format: Direct JSON object (try as Any first, then cast)
            let anyValue = try container.decode(AnyCodable.self, forKey: .apiResponse)
            if let jsonObject = anyValue.value as? [String: Any] {
                apiResponse = jsonObject
            } else {
                throw DecodingError.dataCorruptedError(forKey: .apiResponse, in: container, debugDescription: "Invalid JSON object format")
            }
        }
        
        // Handle timestamps with flexible format
        let createdAtString = try container.decode(String.self, forKey: .createdAt)
        if let date = parseFlexibleDate(createdAtString) {
            createdAt = date
        } else {
            // Fallback: use current date if parsing fails
            print("⚠️ [CACHE] Could not parse created_at: \(createdAtString), using current date")
            createdAt = Date()
        }
        
        let updatedAtString = try container.decode(String.self, forKey: .updatedAt)
        if let date = parseFlexibleDate(updatedAtString) {
            updatedAt = date
        } else {
            // Fallback: use current date if parsing fails
            print("⚠️ [CACHE] Could not parse updated_at: \(updatedAtString), using current date")
            updatedAt = Date()
        }
    }
    
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        
        try container.encode(id, forKey: .id)
        try container.encode(orgIdentifier, forKey: .orgIdentifier)
        
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        try container.encode(dateFormatter.string(from: businessDate), forKey: .businessDate)
        
        // Encode configuration_id
        try container.encode(configurationId, forKey: .configurationId)
        
        // Encode JSONB api_response using AnyCodable to handle [String: Any]
        // This prevents Base64 encoding in Supabase
        try container.encode(AnyCodable(apiResponse), forKey: .apiResponse)
        
        try container.encode(ISO8601DateFormatter().string(from: createdAt), forKey: .createdAt)
        try container.encode(ISO8601DateFormatter().string(from: updatedAt), forKey: .updatedAt)
    }
    
    // MARK: - Helper Methods for Views
    
    /// Extract location data from API response for UI compatibility
    func extractLocationData() -> [LocationData] {
        guard let dailyTotals = apiResponse["dailyTotals"] as? [[String: Any]] else {
            return []
        }
        
        let locationData: [LocationData] = dailyTotals.compactMap { total in
            guard let locRef = total["locRef"] as? String else {
                return nil
            }
            
            // Handle both Int and Double for salesAmount
            let salesAmount: Double
            if let doubleValue = total["salesAmount"] as? Double {
                salesAmount = doubleValue
            } else if let intValue = total["salesAmount"] as? Int {
                salesAmount = Double(intValue)
            } else if let numberValue = total["salesAmount"] as? NSNumber {
                salesAmount = numberValue.doubleValue
            } else {
                return nil
            }
            
            return LocationData(
                locRef: locRef,
                salesAmount: salesAmount,
                locationName: total["locationName"] as? String ?? ""
            )
        }
        
        // Sort by sales amount descending (highest sales first)
        return locationData.sorted { $0.salesAmount > $1.salesAmount }
    }
    
    /// Get total sales across all locations
    func getTotalSales() -> Double {
        // Prefer top-level aggregated total if present
        if let total = apiResponse["totalSales"] as? Double {
            return total
        }
        if let totalNumber = apiResponse["totalSales"] as? NSNumber {
            return totalNumber.doubleValue
        }
        // Fallback: sum of dailyTotals[].salesAmount
        return extractLocationData().reduce(0) { $0 + $1.salesAmount }
    }
    
    /// Get total sales for a specific location
    func getTotalSales(for locationFilter: String) -> Double {
        return extractLocationData()
            .filter { $0.locRef == locationFilter }
            .reduce(0) { $0 + $1.salesAmount }
    }
    
    /// Get count of locations with sales > 0
    func getLocationCount() -> Int {
        // Prefer top-level aggregated counts if present
        if let count = apiResponse["locationsWithSales"] as? Int {
            return count
        }
        if let countNumber = apiResponse["locationsWithSales"] as? NSNumber {
            return countNumber.intValue
        }
        if let count = apiResponse["locationCount"] as? Int { // legacy/alias
            return count
        }
        if let countNumber = apiResponse["locationCount"] as? NSNumber {
            return countNumber.intValue
        }
        // Fallback: compute from dailyTotals
        return extractLocationData().filter { $0.salesAmount > 0 }.count
    }
    
    /// Get location count for a specific location (always 1 if location has sales, 0 otherwise)
    func getLocationCount(for locationFilter: String) -> Int {
        let locationData = extractLocationData().first { $0.locRef == locationFilter }
        return (locationData?.salesAmount ?? 0) > 0 ? 1 : 0
    }
    
    /// Get total ticket count from all locations
    func getTotalTicketCount() -> Int {
        // First try to get the pre-calculated totalTickets from the response
        if let totalTickets = apiResponse["totalTickets"] as? Int {
            return totalTickets
        }
        
        // Fallback: calculate from dailyTotals
        guard let dailyTotals = apiResponse["dailyTotals"] as? [[String: Any]] else {
            return 0
        }
        
        var totalTickets = 0
        
        for total in dailyTotals {
            // Try to get ticketCount directly from the location
            if let ticketCount = total["ticketCount"] as? Int {
                totalTickets += ticketCount
            } else {
                // Fallback: try to get from revenueCenters (old format)
                if let revenueCenters = total["revenueCenters"] as? [[String: Any]] {
                    for revenueCenter in revenueCenters {
                        if let chkCnt = revenueCenter["chkCnt"] as? Int {
                            totalTickets += chkCnt
                        }
                    }
                }
            }
        }
        
        return totalTickets
    }
    
    /// Get total tax across all locations and revenue centers
    func getTotalTax() -> Double {
        // Prefer top-level aggregated tax if present
        if let tax = apiResponse["totalTax"] as? Double {
            return tax
        }
        if let taxNumber = apiResponse["totalTax"] as? NSNumber {
            return taxNumber.doubleValue
        }
        // Fallback: sum tax from revenue centers in dailyTotals (legacy format)
        guard let dailyTotals = apiResponse["dailyTotals"] as? [[String: Any]] else {
            return 0.0
        }
        var totalTax = 0.0
        for total in dailyTotals {
            if let revenueCenters = total["revenueCenters"] as? [[String: Any]] {
                for revenueCenter in revenueCenters {
                    if let taxCollTtl = revenueCenter["taxCollTtl"] as? Double {
                        totalTax += taxCollTtl
                    } else if let taxNumber = revenueCenter["taxCollTtl"] as? NSNumber {
                        totalTax += taxNumber.doubleValue
                    }
                }
            }
        }
        return totalTax
    }
    
    /// Uses top-level aggregated fields; falls back handled by individual getters.
    func getNetSales() -> Double {
        // Use pre-calculated values from the JSONB api_response instead of recalculating
        let totalSales = apiResponse["totalSales"] as? Double ?? 0.0
        let totalTax = apiResponse["totalTax"] as? Double ?? 0.0
        return totalSales - totalTax
    }
}

// MARK: - Helper Struct for Location Data
struct LocationData: Identifiable {
    let id = UUID()
    let locRef: String
    let salesAmount: Double
    let locationName: String
}

// MARK: - Order Type Daily Cache Models

/// Cache model for Oracle BIAPI getOrderTypeDailyTotals responses
struct OrderTypeDailyCache: Codable, Identifiable {
    let id: UUID
    let orgIdentifier: String
    let businessDate: Date
    let configurationId: UUID
    let apiResponse: [String: Any]
    let createdAt: Date
    let updatedAt: Date
    
    enum CodingKeys: String, CodingKey {
        case id
        case orgIdentifier = "org_identifier"
        case businessDate = "business_date"
        case configurationId = "configuration_id"
        case apiResponse = "api_response"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
    
    init(id: UUID = UUID(), orgIdentifier: String, businessDate: Date, configurationId: UUID, apiResponse: [String: Any], createdAt: Date = Date(), updatedAt: Date = Date()) {
        self.id = id
        self.orgIdentifier = orgIdentifier
        self.businessDate = businessDate
        self.configurationId = configurationId
        self.apiResponse = apiResponse
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        
        self.id = try container.decode(UUID.self, forKey: .id)
        self.orgIdentifier = try container.decode(String.self, forKey: .orgIdentifier)
        self.configurationId = try container.decode(UUID.self, forKey: .configurationId)
        self.createdAt = try parseFlexibleDate(container.decode(String.self, forKey: .createdAt)) ?? Date()
        self.updatedAt = try parseFlexibleDate(container.decode(String.self, forKey: .updatedAt)) ?? Date()
        
        // Handle business date
        let businessDateString = try container.decode(String.self, forKey: .businessDate)
        self.businessDate = try parseBusinessDate(businessDateString)
        
        // Handle JSONB api_response using AnyCodable
        if let anyResponse = try container.decodeIfPresent(AnyCodable.self, forKey: .apiResponse) {
            if let responseDict = anyResponse.value as? [String: Any] {
                self.apiResponse = responseDict
            } else {
                self.apiResponse = [:]
            }
        } else {
            self.apiResponse = [:]
        }
    }
    
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(orgIdentifier, forKey: .orgIdentifier)
        try container.encode(configurationId, forKey: .configurationId)
        try container.encode(businessDate, forKey: .businessDate)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(updatedAt, forKey: .updatedAt)
        
        // Encode JSONB api_response using AnyCodable to handle [String: Any] 
        // This prevents Base64 encoding in Supabase
        try container.encode(AnyCodable(apiResponse), forKey: .apiResponse)
    }
}

/// Oracle BIAPI Order Type Daily Totals Response
struct OrderTypeDailyTotalsResponse: Codable {
    let locRef: String
    let busDt: String
    let revenueCenters: [OrderTypeRevenueCenter]?
    
    enum CodingKeys: String, CodingKey {
        case locRef
        case busDt
        case revenueCenters
    }
}

/// Revenue center with order types
struct OrderTypeRevenueCenter: Codable {
    let rvcNum: Int
    let orderTypes: [OrderTypeDetails]?
}

/// Order type details from Oracle BIAPI
struct OrderTypeDetails: Codable {
    let ocNum: Int?
    let otNum: Int
    let netSlsTtl: Double
    let chkCnt: Int?
    let taxColTtl: Double?
    
    // We only decode the fields we need, ignoring the rest
    enum CodingKeys: String, CodingKey {
        case ocNum
        case otNum
        case netSlsTtl
        case chkCnt
        case taxColTtl
    }
}

/// Processed order type data for display
struct OrderTypeData: Identifiable {
    let id = UUID()
    let otNum: Int
    let netSlsTtl: Double
    let chkCnt: Int
    let taxColTtl: Double
    let locationRef: String
    let businessDate: String
    
    init(otNum: Int, netSlsTtl: Double, chkCnt: Int?, taxColTtl: Double?, locationRef: String, businessDate: String) {
        self.otNum = otNum
        self.netSlsTtl = netSlsTtl
        self.chkCnt = chkCnt ?? 0
        self.taxColTtl = taxColTtl ?? 0.0
        self.locationRef = locationRef
        self.businessDate = businessDate
    }
}

// MARK: - Aggregated Order Type Data for UI
struct OrderTypeAggregated: Identifiable {
    let id = UUID()
    let orderType: String
    var totalSales: Double
    var ticketCount: Int
    var locationBreakdown: [String: Double]
    
    init(orderType: String, totalSales: Double, ticketCount: Int, locationBreakdown: [String: Double]) {
        self.orderType = orderType
        self.totalSales = totalSales
        self.ticketCount = ticketCount
        self.locationBreakdown = locationBreakdown
    }
}

// MARK: - Order Type Cache Extensions

extension OrderTypeDailyCache {
    /// Extract order type data from the cached API response
    func extractOrderTypeData() -> [OrderTypeData] {
        var orderTypes: [OrderTypeData] = []
        
        // Try to parse as array first (multiple locations)
        if let locationsArray = apiResponse["locations"] as? [[String: Any]] {
            for locationData in locationsArray {
                let locRef = locationData["locRef"] as? String ?? ""
                let busDt = locationData["busDt"] as? String ?? ""
                
                if let revenueCenters = locationData["revenueCenters"] as? [[String: Any]] {
                    for revenueCenter in revenueCenters {
                        if let orderTypesArray = revenueCenter["orderTypes"] as? [[String: Any]] {
                            for orderTypeDict in orderTypesArray {
                                if let otNum = orderTypeDict["otNum"] as? Int,
                                   let netSlsTtl = orderTypeDict["netSlsTtl"] as? Double {
                                    let chkCnt = orderTypeDict["chkCnt"] as? Int
                                    let taxColTtl = orderTypeDict["taxColTtl"] as? Double
                                    
                                    let orderType = OrderTypeData(
                                        otNum: otNum,
                                        netSlsTtl: netSlsTtl,
                                        chkCnt: chkCnt,
                                        taxColTtl: taxColTtl,
                                        locationRef: locRef,
                                        businessDate: busDt
                                    )
                                    orderTypes.append(orderType)
                                }
                            }
                        }
                    }
                }
            }
        }
        // Try to parse as single location response
        else if let locRef = apiResponse["locRef"] as? String,
                let busDt = apiResponse["busDt"] as? String,
                let revenueCenters = apiResponse["revenueCenters"] as? [[String: Any]] {
            for revenueCenter in revenueCenters {
                if let orderTypesArray = revenueCenter["orderTypes"] as? [[String: Any]] {
                    for orderTypeDict in orderTypesArray {
                        if let otNum = orderTypeDict["otNum"] as? Int,
                           let netSlsTtl = orderTypeDict["netSlsTtl"] as? Double {
                            let chkCnt = orderTypeDict["chkCnt"] as? Int
                            let taxColTtl = orderTypeDict["taxColTtl"] as? Double
                            
                            let orderType = OrderTypeData(
                                otNum: otNum,
                                netSlsTtl: netSlsTtl,
                                chkCnt: chkCnt,
                                taxColTtl: taxColTtl,
                                locationRef: locRef,
                                businessDate: busDt
                            )
                            orderTypes.append(orderType)
                        }
                    }
                }
            }
        }
        
        return orderTypes
    }
    
    /// Get aggregated order type totals by otNum
    func getAggregatedOrderTypes() -> [String: OrderTypeData] {
        let allOrderTypes = extractOrderTypeData()
        var aggregated: [String: OrderTypeData] = [:]
        
        for orderType in allOrderTypes {
            let key = "\(orderType.otNum)"
            
            if let existing = aggregated[key] {
                // Aggregate values
                aggregated[key] = OrderTypeData(
                    otNum: orderType.otNum,
                    netSlsTtl: existing.netSlsTtl + orderType.netSlsTtl,
                    chkCnt: existing.chkCnt + orderType.chkCnt,
                    taxColTtl: existing.taxColTtl + orderType.taxColTtl,
                    locationRef: "Multiple",
                    businessDate: orderType.businessDate
                )
            } else {
                aggregated[key] = orderType
            }
        }
        
        return aggregated
    }
    
    /// Get total sales for all order types
    func getTotalSales() -> Double {
        return extractOrderTypeData().reduce(0) { $0 + $1.netSlsTtl }
    }
    
    /// Get total check count for all order types
    func getTotalCheckCount() -> Int {
        return extractOrderTypeData().reduce(0) { $0 + $1.chkCnt }
    }
}

// MARK: - Helper Functions
func parseFlexibleDate(_ dateString: String) -> Date? {
    // Try ISO8601DateFormatter first (handles UTC correctly)
    let isoFormatter = ISO8601DateFormatter()
    if let date = isoFormatter.date(from: dateString) {
        return date
    }
    
    // Try PostgreSQL timestamp format (assume UTC)
    let formatter1 = DateFormatter()
    formatter1.dateFormat = "yyyy-MM-dd HH:mm:ss"
    formatter1.timeZone = TimeZone(abbreviation: "UTC") // Force UTC
    
    if let date = formatter1.date(from: dateString) {
        return date
    }
    
    // Try with timezone info
    let formatter2 = DateFormatter()
    formatter2.dateFormat = "yyyy-MM-dd HH:mm:ssZ"
    formatter2.timeZone = TimeZone(abbreviation: "UTC") // Force UTC
    
    if let date = formatter2.date(from: dateString) {
        return date
    }
    
    // Try format: 2025-08-21T10:47:28 (assume UTC)
    let formatter3 = DateFormatter()
    formatter3.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
    formatter3.timeZone = TimeZone(abbreviation: "UTC") // Force UTC
    
    if let date = formatter3.date(from: dateString) {
        return date
    }
    
    return nil
}

func parseBusinessDate(_ dateString: String) throws -> Date {
    // Try date-only format first (most common for business dates)
    let dateFormatter = DateFormatter()
    dateFormatter.dateFormat = "yyyy-MM-dd"
    dateFormatter.timeZone = TimeZone.current // Use local timezone for business dates
    
    if let date = dateFormatter.date(from: dateString) {
        return date
    }
    
    // Try with flexible date parsing as fallback
    if let date = parseFlexibleDate(dateString) {
        return date
    }
    
    // If all parsing fails, throw an error
    throw DecodingError.dataCorrupted(
        DecodingError.Context(
            codingPath: [],
            debugDescription: "Unable to parse business date from string: \(dateString)"
        )
    )
}

// MARK: - Extension for TicketDetailView compatibility
extension DailySalesCacheByLocRef {
    /// Extract location info for TicketDetailView compatibility
    var extractedLocRef: String {
        if let dailyTotals = apiResponse["dailyTotals"] as? [[String: Any]],
           let firstTotal = dailyTotals.first,
           let locRef = firstTotal["locRef"] as? String {
            return locRef
        }
        return "Unknown"
    }
    
    var extractedLocationName: String {
        if let dailyTotals = apiResponse["dailyTotals"] as? [[String: Any]],
           let firstTotal = dailyTotals.first,
           let locationName = firstTotal["locationName"] as? String,
           !locationName.isEmpty {
            return locationName
        }
        return extractedLocRef
    }
}
