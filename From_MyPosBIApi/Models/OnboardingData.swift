import Foundation

/// Temporary data model for collecting onboarding information
class OnboardingData: ObservableObject {
    // Step 1: Configuration basics
    @Published var configurationName = ""
    @Published var authURL = ""
    @Published var orgIdentifier = ""
    @Published var oracleUsername = ""
    @Published var oraclePassword = ""
    @Published var clientId = ""
    
    // Step 2: Location and BIAPI
    @Published var defaultLocRef = ""
    @Published var biApiURL = ""
    
    // Validation state
    @Published var validationErrors: [String] = []
    @Published var testCompletedSuccessfully = false
    
    /// Convert onboarding data to BIAPIConfiguration
    func toBIAPIConfiguration(userId: String?) -> BIAPIConfiguration {
        return BIAPIConfiguration(
            configurationName: configurationName.trimmingCharacters(in: .whitespacesAndNewlines),
            baseURL: biApiURL.trimmingCharacters(in: .whitespacesAndNewlines),
            orgIdentifier: orgIdentifier.trimmingCharacters(in: .whitespacesAndNewlines),
            authURL: authURL.trimmingCharacters(in: .whitespacesAndNewlines),
            clientId: clientId.trimmingCharacters(in: .whitespacesAndNewlines),
            isActive: true,
            userId: userId,
            oracleUsername: oracleUsername.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : oracleUsername.trimmingCharacters(in: .whitespacesAndNewlines),
            oraclePassword: oraclePassword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : oraclePassword.trimmingCharacters(in: .whitespacesAndNewlines),
            defaultLocRef: defaultLocRef.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : defaultLocRef.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }
    
    /// Validate Step 1 data - returns validation errors without modifying published state
    func validateStep1() -> (isValid: Bool, errors: [String]) {
        var errors: [String] = []
        
        let trimmedName = configurationName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedAuthURL = authURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedOrgId = orgIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedUsername = oracleUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPassword = oraclePassword.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedClientId = clientId.trimmingCharacters(in: .whitespacesAndNewlines)
        
        if trimmedName.isEmpty {
            errors.append("Configuration name is required")
        }
        
        if trimmedAuthURL.isEmpty {
            errors.append("Authentication URL is required")
        } else if URL(string: trimmedAuthURL) == nil {
            errors.append("Authentication URL is not valid")
        }
        
        if trimmedOrgId.isEmpty {
            errors.append("Organization ID is required")
        } else if trimmedOrgId.count > 3 {
            errors.append("Organization ID must be maximum 3 characters")
        }
        
        if trimmedUsername.isEmpty {
            errors.append("Oracle username is required")
        }
        
        if trimmedPassword.isEmpty {
            errors.append("Oracle password is required")
        }
        
        if trimmedClientId.isEmpty {
            errors.append("Client ID is required")
        }
        
        return (errors.isEmpty, errors)
    }
    
    /// Validate Step 2 data - returns validation errors without modifying published state
    func validateStep2() -> (isValid: Bool, errors: [String]) {
        var errors: [String] = []
        
        let trimmedLocRef = defaultLocRef.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBiApiURL = biApiURL.trimmingCharacters(in: .whitespacesAndNewlines)
        
        if trimmedLocRef.isEmpty {
            errors.append("Location Reference (LocRef) is required")
        }
        
        if trimmedBiApiURL.isEmpty {
            errors.append("BIAPI URL is required")
        } else if URL(string: trimmedBiApiURL) == nil {
            errors.append("BIAPI URL is not valid")
        }
        
        return (errors.isEmpty, errors)
    }
    
    /// Get constructed API endpoint preview
    var constructedAPIEndpoint: String {
        let cleanBaseURL = biApiURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let cleanOrgId = orgIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        
        if cleanBaseURL.isEmpty || cleanOrgId.isEmpty {
            return "Complete the form to see API endpoint"
        }
        
        return "\(cleanBaseURL)/bi/v1/\(cleanOrgId)"
    }
    
    /// Get constructed auth endpoint preview
    var constructedAuthEndpoint: String {
        let cleanAuthURL = authURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        
        if cleanAuthURL.isEmpty {
            return "Complete the form to see auth endpoint"
        }
        
        return "\(cleanAuthURL)/oidc-provider/v1/oauth2/authorize"
    }
    
    /// Reset all data
    func reset() {
        configurationName = ""
        authURL = ""
        orgIdentifier = ""
        oracleUsername = ""
        oraclePassword = ""
        clientId = ""
        defaultLocRef = ""
        biApiURL = ""
        validationErrors.removeAll()
        testCompletedSuccessfully = false
    }
}

/// Enum representing onboarding steps
enum OnboardingStep: Int, CaseIterable {
    case configuration = 1
    case location = 2
    case validation = 3
    
    var title: String {
        switch self {
        case .configuration:
            return "Configuration"
        case .location:
            return "Location Setup"
        case .validation:
            return "Validation"
        }
    }
    
    var description: String {
        switch self {
        case .configuration:
            return "Set up your Oracle BI connection"
        case .location:
            return "Configure location and API settings"
        case .validation:
            return "Verify and complete setup"
        }
    }
    
    var iconName: String {
        switch self {
        case .configuration:
            return "gearshape.fill"
        case .location:
            return "location.fill"
        case .validation:
            return "checkmark.seal.fill"
        }
    }
}