import Foundation

/// Model representing a user profile with roles and privileges
struct UserProfile: Codable, Identifiable {
    let id: UUID // user_id from auth.users
    let adminRole: Bool
    let displayName: String?
    let createdAt: Date
    let updatedAt: Date
    
    enum CodingKeys: String, CodingKey {
        case id = "user_id"
        case adminRole = "admin_role"
        case displayName = "display_name"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
    
    /// Initializer for creating a new user profile
    init(userId: UUID, adminRole: Bool = false, displayName: String? = nil) {
        self.id = userId
        self.adminRole = adminRole
        self.displayName = displayName
        self.createdAt = Date()
        self.updatedAt = Date()
    }
    
    /// Initializer for updating existing profile (preserves ID and createdAt)
    init(id: UUID, adminRole: Bool, displayName: String?, createdAt: Date) {
        self.id = id
        self.adminRole = adminRole
        self.displayName = displayName
        self.createdAt = createdAt
        self.updatedAt = Date()
    }
    
    /// Check if the user has admin privileges
    var isAdmin: Bool {
        return adminRole
    }
    
    /// Display name or fallback to user ID
    var displayNameOrId: String {
        return displayName ?? id.uuidString
    }
    
    // MARK: - Codable Implementation
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        
        id = try container.decode(UUID.self, forKey: .id)
        adminRole = try container.decode(Bool.self, forKey: .adminRole)
        displayName = try container.decodeIfPresent(String.self, forKey: .displayName)
        
        // Decode dates
        let createdAtString = try container.decode(String.self, forKey: .createdAt)
        let updatedAtString = try container.decode(String.self, forKey: .updatedAt)
        
        let dateFormatter = ISO8601DateFormatter()
        dateFormatter.formatOptions = [.withInternetDateTime]
        
        createdAt = dateFormatter.date(from: createdAtString) ?? Date()
        updatedAt = dateFormatter.date(from: updatedAtString) ?? Date()
    }
    
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        
        try container.encode(id, forKey: .id)
        try container.encode(adminRole, forKey: .adminRole)
        try container.encodeIfPresent(displayName, forKey: .displayName)
        
        // Encode dates as ISO 8601 strings
        let dateFormatter = ISO8601DateFormatter()
        dateFormatter.formatOptions = [.withInternetDateTime]
        
        try container.encode(dateFormatter.string(from: createdAt), forKey: .createdAt)
        try container.encode(dateFormatter.string(from: updatedAt), forKey: .updatedAt)
    }
}

// MARK: - User Profile Extensions

extension UserProfile {
    /// Role status for UI display
    var roleStatus: UserRoleStatus {
        return adminRole ? .admin : .user
    }
    
    /// Role description for UI display
    var roleDescription: String {
        switch roleStatus {
        case .admin:
            return "Administrator"
        case .user:
            return "Standard User"
        }
    }
    
    /// Role color for UI display
    var roleColor: String {
        switch roleStatus {
        case .admin:
            return "orange"
        case .user:
            return "blue"
        }
    }
    
    /// Role system image for UI display
    var roleSystemImage: String {
        switch roleStatus {
        case .admin:
            return "crown.fill"
        case .user:
            return "person.fill"
        }
    }
}

/// Enum representing user role status
enum UserRoleStatus: String, CaseIterable {
    case admin = "Admin"
    case user = "User"
    
    var color: String {
        switch self {
        case .admin:
            return "orange"
        case .user:
            return "blue"
        }
    }
    
    var systemImage: String {
        switch self {
        case .admin:
            return "crown.fill"
        case .user:
            return "person.fill"
        }
    }
}
