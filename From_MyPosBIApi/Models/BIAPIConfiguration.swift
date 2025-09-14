import Foundation

/// Configuration for Oracle BIAPI connection
struct BIAPIConfiguration: Codable, Identifiable, Equatable {
    let id: UUID
    let configurationName: String
    let baseURL: String
    let orgIdentifier: String
    let isActive: Bool
    let createdAt: Date
    let updatedAt: Date
    
    // OAuth2 Configuration
    let authURL: String
    let clientId: String
    let clientSecret: String?
    
    // Oracle User Credentials (saved per user)
    let userId: String?
    let oracleUsername: String?
    let oraclePassword: String?
    
    // Location Configuration
    let locRefBlacklist: [String]
    let defaultLocRef: String?
    
    // Quarter Hour Configuration (Phase 2)
    let useQuarterHourForSales: Bool
    
    enum CodingKeys: String, CodingKey {
        case id
        case configurationName = "configuration_name"
        case baseURL = "base_url"
        case orgIdentifier = "org_identifier"
        case isActive = "is_active"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case authURL = "auth_url"
        case clientId = "client_id"
        case clientSecret = "client_secret"
        case userId = "user_id"
        case oracleUsername = "oracle_username"
        case oraclePassword = "oracle_password"
        case locRefBlacklist = "loc_ref_blacklist"
        case defaultLocRef = "default_loc_ref"
        case useQuarterHourForSales = "use_quarter_hour_for_sales"
    }
    
    init(configurationName: String, baseURL: String, orgIdentifier: String, authURL: String, clientId: String, clientSecret: String? = nil, isActive: Bool = true, userId: String? = nil, oracleUsername: String? = nil, oraclePassword: String? = nil, locRefBlacklist: [String] = [], defaultLocRef: String? = nil, useQuarterHourForSales: Bool = false) {
        self.id = UUID()
        self.configurationName = configurationName
        self.baseURL = baseURL
        self.orgIdentifier = orgIdentifier
        self.authURL = authURL
        self.clientId = clientId
        self.clientSecret = clientSecret
        self.isActive = isActive
        self.createdAt = Date()
        self.updatedAt = Date()
        self.userId = userId
        self.oracleUsername = oracleUsername
        self.oraclePassword = oraclePassword
        self.locRefBlacklist = locRefBlacklist
        self.defaultLocRef = defaultLocRef
        self.useQuarterHourForSales = useQuarterHourForSales
    }
    
    init(id: UUID, configurationName: String, baseURL: String, orgIdentifier: String, authURL: String, clientId: String, clientSecret: String? = nil, isActive: Bool = true, createdAt: Date, userId: String? = nil, oracleUsername: String? = nil, oraclePassword: String? = nil, locRefBlacklist: [String] = [], defaultLocRef: String? = nil, useQuarterHourForSales: Bool = false) {
        self.id = id
        self.configurationName = configurationName
        self.baseURL = baseURL
        self.orgIdentifier = orgIdentifier
        self.authURL = authURL
        self.clientId = clientId
        self.clientSecret = clientSecret
        self.isActive = isActive
        self.createdAt = createdAt
        self.updatedAt = Date()
        self.userId = userId
        self.oracleUsername = oracleUsername
        self.oraclePassword = oraclePassword
        self.locRefBlacklist = locRefBlacklist
        self.defaultLocRef = defaultLocRef
        self.useQuarterHourForSales = useQuarterHourForSales
    }
    
    var fullAPIBaseURL: String {
        let cleanBaseURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        
        return "\(cleanBaseURL)/bi/v1/\(orgIdentifier)"
    }
    
    var authorizationURL: String {
        let cleanAuthURL = authURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        
        return "\(cleanAuthURL)/oidc-provider/v1/oauth2/authorize"
    }
    
    var signinURL: String {
        let cleanAuthURL = authURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        
        return "\(cleanAuthURL)/oidc-provider/v1/oauth2/signin"
    }
    
    var tokenURL: String {
        let cleanAuthURL = authURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        
        return "\(cleanAuthURL)/oidc-provider/v1/oauth2/token"
    }
    
    var isValid: Bool {
        return !configurationName.isEmpty &&
               !baseURL.isEmpty &&
               !orgIdentifier.isEmpty &&
               !authURL.isEmpty &&
               !clientId.isEmpty &&
               URL(string: baseURL) != nil &&
               URL(string: authURL) != nil
    }
    
    // MARK: - Fixed Optimized Settings (Always L1+L2 Cache)
    var batchSize: Int { return 10 }
    var useProgressivePipeline: Bool { return true }
    var useHybridCache: Bool { return true }
    var localCacheEnabled: Bool { return false } // DISABLED: Using Supabase cache only
    
    // MARK: - Quarter Hour Totals Configuration (Phase 2 Configurable)
    // useQuarterHourForSales is now a stored property (defined above)
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        
        id = try container.decode(UUID.self, forKey: .id)
        configurationName = try container.decode(String.self, forKey: .configurationName)
        baseURL = try container.decode(String.self, forKey: .baseURL)
        orgIdentifier = try container.decode(String.self, forKey: .orgIdentifier)
        isActive = try container.decode(Bool.self, forKey: .isActive)
        authURL = try container.decode(String.self, forKey: .authURL)
        clientId = try container.decode(String.self, forKey: .clientId)
        clientSecret = try container.decodeIfPresent(String.self, forKey: .clientSecret)
        userId = try container.decodeIfPresent(String.self, forKey: .userId)
        oracleUsername = try container.decodeIfPresent(String.self, forKey: .oracleUsername)
        oraclePassword = try container.decodeIfPresent(String.self, forKey: .oraclePassword)
        
        let createdAtString = try container.decode(String.self, forKey: .createdAt)
        let updatedAtString = try container.decode(String.self, forKey: .updatedAt)
        
        let dateFormatter = ISO8601DateFormatter()
        dateFormatter.formatOptions = [.withInternetDateTime]
        
        createdAt = dateFormatter.date(from: createdAtString) ?? Date()
        updatedAt = dateFormatter.date(from: updatedAtString) ?? Date()
        
        locRefBlacklist = try container.decodeIfPresent([String].self, forKey: .locRefBlacklist) ?? []
        defaultLocRef = try container.decodeIfPresent(String.self, forKey: .defaultLocRef)
        useQuarterHourForSales = try container.decodeIfPresent(Bool.self, forKey: .useQuarterHourForSales) ?? false
    }
    
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        
        try container.encode(id, forKey: .id)
        try container.encode(configurationName, forKey: .configurationName)
        try container.encode(baseURL, forKey: .baseURL)
        try container.encode(orgIdentifier, forKey: .orgIdentifier)
        try container.encode(isActive, forKey: .isActive)
        try container.encode(authURL, forKey: .authURL)
        try container.encode(clientId, forKey: .clientId)
        try container.encodeIfPresent(clientSecret, forKey: .clientSecret)
        try container.encodeIfPresent(userId, forKey: .userId)
        try container.encodeIfPresent(oracleUsername, forKey: .oracleUsername)
        try container.encodeIfPresent(oraclePassword, forKey: .oraclePassword)
        
        let dateFormatter = ISO8601DateFormatter()
        dateFormatter.formatOptions = [.withInternetDateTime]
        
        try container.encode(dateFormatter.string(from: createdAt), forKey: .createdAt)
        try container.encode(dateFormatter.string(from: updatedAt), forKey: .updatedAt)
        
        try container.encode(locRefBlacklist, forKey: .locRefBlacklist)
        try container.encodeIfPresent(defaultLocRef, forKey: .defaultLocRef)
        try container.encode(useQuarterHourForSales, forKey: .useQuarterHourForSales)
    }
}

/// Model representing a Business Intelligence API token
struct BIAPIToken: Codable, Identifiable {
    let id: UUID
    let configurationId: UUID
    let accessToken: String
    let refreshToken: String?
    let tokenType: String
    let expiresAt: Date?
    let lastUsed: Date?
    let createdAt: Date
    let updatedAt: Date
    let brandCode: String?
    let userId: String?
    
    enum CodingKeys: String, CodingKey {
        case id
        case configurationId = "configuration_id"
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case tokenType = "token_type"
        case expiresAt = "expires_at"
        case lastUsed = "last_used"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case brandCode = "brand_code"
        case userId = "user_id"
    }
    
    /// Initializer for creating a new BIAPI token
    init(configurationId: UUID, accessToken: String, refreshToken: String? = nil, expiresAt: Date? = nil, tokenType: String = "Bearer", lastUsed: Date? = nil, brandCode: String? = nil, userId: String? = nil) {
        self.id = UUID()
        self.configurationId = configurationId
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.tokenType = tokenType
        self.expiresAt = expiresAt
        self.lastUsed = lastUsed
        self.createdAt = Date()
        self.updatedAt = Date()
        self.brandCode = brandCode
        self.userId = userId
    }
}

// MARK: - Token Status Extensions
extension BIAPIToken {
    
    /// Computed property to check if the token is expired
    var isExpired: Bool {
        guard let expiresAt = expiresAt else { 
            // If no expiration date, consider it expired for safety
            return true 
        }
        return Date() > expiresAt
    }
    
    /// Computed property to check if the token expires soon (within 5 minutes)
    var expiresSoon: Bool {
        guard let expiresAt = expiresAt else { return true }
        return Date() > expiresAt.addingTimeInterval(-300) // 5 minutes before expiration
    }
    
    /// Check if the token is valid for API calls
    var isValid: Bool {
        return !isExpired && !accessToken.isEmpty
    }
    
    /// Time remaining until token expiry
    var timeUntilExpiry: TimeInterval? {
        guard let expiresAt = expiresAt else { return nil }
        let remaining = expiresAt.timeIntervalSince(Date())
        return remaining > 0 ? remaining : 0
    }
    
    /// Formatted time until expiry for UI display
    var formattedTimeUntilExpiry: String {
        guard let timeInterval = timeUntilExpiry, timeInterval > 0 else { 
            return "Expired"
        }
        
        let hours = Int(timeInterval) / 3600
        let minutes = Int(timeInterval) % 3600 / 60
        let seconds = Int(timeInterval) % 60
        
        if hours > 0 {
            return String(format: "%dh %dm", hours, minutes)
        } else if minutes > 0 {
            return String(format: "%dm %ds", minutes, seconds)
        } else {
            return String(format: "%ds", seconds)
        }
    }
    
    /// Token status for UI display
    var status: TokenStatus {
        if isExpired {
            return .expired
        } else if expiresSoon {
            return .expiring
        } else {
            return .valid
        }
    }
    
    /// Authorization header value for API requests
    var authorizationHeader: String {
        return "\(tokenType) \(accessToken)"
    }
}

/// Enum representing token status
enum TokenStatus: String, CaseIterable {
    case valid = "Valid"
    case expiring = "Expiring Soon"
    case expired = "Expired"
    
    var color: String {
        switch self {
        case .valid:
            return "green"
        case .expiring:
            return "orange"
        case .expired:
            return "red"
        }
    }
    
    var systemImage: String {
        switch self {
        case .valid:
            return "checkmark.circle.fill"
        case .expiring:
            return "exclamationmark.triangle.fill"
        case .expired:
            return "xmark.circle.fill"
        }
    }
}

/// Request and response models for BIAPI endpoints
struct BIAPIRequest: Codable {
    let locRef: String
}

struct BIAPIResponse<T: Codable>: Codable {
    let data: T?
    let error: String?
    let success: Bool
}

/// Example response model for latest business date
struct LatestBusinessDateResponse: Codable {
    let curUTC: String
    let locRef: String
    let latestBusDt: String
    let softwareVersion: String?
}

/// Error model for BIAPI responses
struct BIAPIError: Codable, Error {
    let code: String
    let message: String
    let details: String?
}