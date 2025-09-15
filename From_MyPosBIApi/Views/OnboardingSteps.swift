import SwiftUI

// MARK: - Step 1: Configuration View

struct Step1ConfigurationView: View {
    @ObservedObject var data: OnboardingData
    let cyanColor: Color
    let lightGray: Color
    let darkCard: Color
    
    @State private var showPassword = false
    
    var body: some View {
        VStack(spacing: 16) {
            // Step header
            StepHeaderView(
                step: .configuration,
                cyanColor: cyanColor,
                lightGray: lightGray
            )
            
            // Configuration form
            VStack(spacing: 16) {
                // Configuration Name
                TechFormField(
                    label: "Configuration Name",
                    placeholder: "e.g., Production Oracle BI",
                    text: $data.configurationName,
                    cyanColor: cyanColor,
                    lightGray: lightGray,
                    darkCard: darkCard,
                    helpText: "A friendly name to identify this configuration"
                )
                
                // Authentication URL
                TechFormField(
                    label: "Authentication URL",
                    placeholder: "https://your-auth-server.com",
                    text: $data.authURL,
                    cyanColor: cyanColor,
                    lightGray: lightGray,
                    darkCard: darkCard,
                    keyboardType: .URL,
                    helpText: "The Oracle Identity Cloud Service (IDCS) authentication URL"
                )
                
                // Organization ID
                TechFormField(
                    label: "Organization ID (max 3 characters)",
                    placeholder: "ABC or 123",
                    text: $data.orgIdentifier,
                    cyanColor: cyanColor,
                    lightGray: lightGray,
                    darkCard: darkCard,
                    helpText: "Your Oracle organization identifier (maximum 3 characters)"
                )
                .onChange(of: data.orgIdentifier) { _, newValue in
                    // Limit to 3 characters
                    let filtered = String(newValue.prefix(3))
                    if filtered != newValue {
                        data.orgIdentifier = filtered
                    }
                }
                
                // Oracle Credentials Section
                TechSectionCard(
                    title: "Oracle Credentials",
                    cyanColor: cyanColor,
                    darkCard: darkCard
                ) {
                    VStack(spacing: 16) {
                        // Username
                        TechFormField(
                            label: "Oracle Username",
                            placeholder: "Enter your Oracle username",
                            text: $data.oracleUsername,
                            cyanColor: cyanColor,
                            lightGray: lightGray,
                            darkCard: darkCard,
                            helpText: "Your Oracle database username"
                        )
                        
                        // Password
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("Oracle Password")
                                    .font(.caption)
                                    .fontWeight(.medium)
                                    .foregroundColor(lightGray)
                                
                                Spacer()
                                
                                Button(action: { showPassword.toggle() }) {
                                    Image(systemName: showPassword ? "eye.slash" : "eye")
                                        .font(.caption)
                                        .foregroundColor(cyanColor.opacity(0.7))
                                }
                            }
                            
                            HStack {
                                Group {
                                    if showPassword {
                                        TextField("Enter Oracle password", text: $data.oraclePassword)
                                    } else {
                                        SecureField("Enter Oracle password", text: $data.oraclePassword)
                                    }
                                }
                                .foregroundColor(.white)
                                .padding(12)
                                .background(darkCard.opacity(0.3))
                                .cornerRadius(12)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12)
                                        .stroke(cyanColor.opacity(0.2), lineWidth: 1)
                                )
                            }
                            
                            Text("Your Oracle database password")
                                .font(.caption2)
                                .foregroundColor(lightGray.opacity(0.7))
                        }
                    }
                }
                
                // Client ID
                TechFormField(
                    label: "Client ID",
                    placeholder: "Enter OAuth2 client ID",
                    text: $data.clientId,
                    cyanColor: cyanColor,
                    lightGray: lightGray,
                    darkCard: darkCard,
                    helpText: "Your OAuth2 application client identifier"
                )
            }
            
            // Validation errors
            if !data.validationErrors.isEmpty {
                TechErrorCard(
                    errors: data.validationErrors,
                    cyanColor: cyanColor,
                    darkCard: darkCard
                )
            }
            
            Spacer(minLength: 20)
        }
    }
}

// MARK: - Step 2: Location View

struct Step2LocationView: View {
    @ObservedObject var data: OnboardingData
    let cyanColor: Color
    let lightGray: Color
    let darkCard: Color
    
    var body: some View {
        VStack(spacing: 16) {
            // Step header
            StepHeaderView(
                step: .location,
                cyanColor: cyanColor,
                lightGray: lightGray
            )
            
            // Location form
            VStack(spacing: 16) {
                // Location Reference
                TechFormField(
                    label: "Location Reference (LocRef)",
                    placeholder: "e.g., 001, STORE01, HQ",
                    text: $data.defaultLocRef,
                    cyanColor: cyanColor,
                    lightGray: lightGray,
                    darkCard: darkCard,
                    helpText: "Your Oracle POS location identifier used for API calls"
                )
                
                // BIAPI URL
                TechFormField(
                    label: "BIAPI URL (R&A URL)",
                    placeholder: "https://your-biapi-server.com",
                    text: $data.biApiURL,
                    cyanColor: cyanColor,
                    lightGray: lightGray,
                    darkCard: darkCard,
                    keyboardType: .URL,
                    helpText: "The Oracle Business Intelligence API server URL (also known as R&A URL)"
                )
                
                // API Endpoint Preview
                if !data.biApiURL.isEmpty && !data.orgIdentifier.isEmpty {
                    TechSectionCard(
                        title: "API Endpoint Preview",
                        cyanColor: cyanColor,
                        darkCard: darkCard
                    ) {
                        VStack(alignment: .leading, spacing: 12) {
                            // Full API URL
                            VStack(alignment: .leading, spacing: 4) {
                                Text("BIAPI Endpoint:")
                                    .font(.caption)
                                    .foregroundColor(lightGray)
                                
                                Text(data.constructedAPIEndpoint)
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundColor(cyanColor)
                                    .padding(8)
                                    .background(darkCard.opacity(0.5))
                                    .cornerRadius(6)
                            }
                            
                            // Auth endpoint
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Authentication Endpoint:")
                                    .font(.caption)
                                    .foregroundColor(lightGray)
                                
                                Text(data.constructedAuthEndpoint)
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundColor(cyanColor.opacity(0.8))
                                    .padding(8)
                                    .background(darkCard.opacity(0.5))
                                    .cornerRadius(6)
                            }
                        }
                    }
                }
            }
            
            // Validation errors
            if !data.validationErrors.isEmpty {
                TechErrorCard(
                    errors: data.validationErrors,
                    cyanColor: cyanColor,
                    darkCard: darkCard
                )
            }
            
            Spacer(minLength: 20)
        }
    }
}

// MARK: - Step 3: Validation View

struct Step3ValidationView: View {
    @ObservedObject var data: OnboardingData
    let cyanColor: Color
    let lightGray: Color
    let darkCard: Color
    let onComplete: () -> Void
    let authManager: AuthManager
    
    @State private var isValidating = false
    @State private var validationResult: ValidationResult?
    
    enum ValidationResult {
        case success
        case failed(String)
    }
    
    var body: some View {
        VStack(spacing: 16) {
            // Step header
            StepHeaderView(
                step: .validation,
                cyanColor: cyanColor,
                lightGray: lightGray
            )
            
            // Configuration summary
            TechSectionCard(
                title: "Configuration Summary",
                cyanColor: cyanColor,
                darkCard: darkCard
            ) {
                VStack(spacing: 16) {
                    ConfigSummaryRow(
                        icon: "tag.fill",
                        label: "Configuration Name",
                        value: data.configurationName,
                        cyanColor: cyanColor,
                        lightGray: lightGray
                    )
                    
                    ConfigSummaryRow(
                        icon: "server.rack",
                        label: "Authentication URL",
                        value: data.authURL,
                        cyanColor: cyanColor,
                        lightGray: lightGray
                    )
                    
                    ConfigSummaryRow(
                        icon: "building.2.fill",
                        label: "Organization ID",
                        value: data.orgIdentifier,
                        cyanColor: cyanColor,
                        lightGray: lightGray
                    )
                    
                    ConfigSummaryRow(
                        icon: "person.fill",
                        label: "Oracle Username",
                        value: data.oracleUsername,
                        cyanColor: cyanColor,
                        lightGray: lightGray
                    )
                    
                    ConfigSummaryRow(
                        icon: "location.fill",
                        label: "Location Reference",
                        value: data.defaultLocRef,
                        cyanColor: cyanColor,
                        lightGray: lightGray
                    )
                    
                    ConfigSummaryRow(
                        icon: "link",
                        label: "BIAPI URL",
                        value: data.biApiURL,
                        cyanColor: cyanColor,
                        lightGray: lightGray
                    )
                }
            }
            
            // Test connection button
            Button(action: {
                Task {
                    await testConnection()
                }
            }) {
                HStack(spacing: 12) {
                    if isValidating {
                        ProgressView()
                            .scaleEffect(0.8)
                    } else {
                        Image(systemName: "antenna.radiowaves.left.and.right")
                            .font(.system(size: 16, weight: .medium))
                    }
                    
                    Text(isValidating ? "Testing Connection..." : "Test Configuration")
                        .fontWeight(.semibold)
                }
                .foregroundColor(.white)
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(cyanColor.opacity(0.8))
                        .shadow(color: cyanColor.opacity(0.3), radius: 8, x: 0, y: 4)
                )
            }
            .buttonStyle(TechButtonStyle())
            .disabled(isValidating)
            
            // Validation result
            if let result = validationResult {
                switch result {
                case .success:
                    TechSuccessCard(
                        message: "Configuration validated successfully! You're ready to start using MyPosBIApi.",
                        cyanColor: cyanColor,
                        darkCard: darkCard
                    )
                    
                case .failed(let error):
                    TechErrorCard(
                        errors: [error],
                        cyanColor: cyanColor,
                        darkCard: darkCard
                    )
                }
            }
            
            Spacer(minLength: 20)
        }
    }
    
    private func testConnection() async {
        isValidating = true
        validationResult = nil
        
        print("🧪 [ONBOARDING_TEST] Starting configuration test...")
        print("🧪 [ONBOARDING_TEST] Configuration: \(data.configurationName)")
        print("🧪 [ONBOARDING_TEST] Auth URL: \(data.authURL)")
        print("🧪 [ONBOARDING_TEST] Org ID: \(data.orgIdentifier)")
        print("🧪 [ONBOARDING_TEST] LocRef: \(data.defaultLocRef)")
        
        var tempConfigurationId: UUID? = nil
        
        do {
            // Step 1: Create a temporary configuration for testing
            let userId = authManager.currentUser?.id.uuidString
            
            // Step 2: Save the temporary configuration to Supabase first
            print("🧪 [ONBOARDING_TEST] Step 1: Saving temporary configuration to Supabase...")
            let configurationService = BIAPIConfigurationService()
            
            // Check if this is the first configuration for this user
            let existingConfigurations = configurationService.configurations.filter { $0.userId == userId }
            let isFirstConfiguration = existingConfigurations.isEmpty
            
            let testConfiguration = BIAPIConfiguration(
                configurationName: data.configurationName,
                baseURL: data.biApiURL,
                orgIdentifier: data.orgIdentifier,
                authURL: data.authURL,
                clientId: data.clientId,
                clientSecret: nil, // Client secret not collected in onboarding
                isActive: isFirstConfiguration, // Set as active if it's the first configuration
                userId: userId, // Use current user ID
                oracleUsername: data.oracleUsername,
                oraclePassword: data.oraclePassword,
                locRefBlacklist: [],
                defaultLocRef: data.defaultLocRef
            )
            
            if isFirstConfiguration {
                print("🧪 [ONBOARDING_TEST] First configuration for user, will be set as active")
            }
            let saveSuccess = await configurationService.saveConfiguration(testConfiguration)
            
            if !saveSuccess {
                let errorMsg = configurationService.errorMessage ?? "Failed to save configuration"
                print("🧪 [ONBOARDING_TEST] ❌ Failed to save configuration: \(errorMsg)")
                await MainActor.run {
                    validationResult = .failed("Failed to save configuration: \(errorMsg)")
                    data.testCompletedSuccessfully = false
                    isValidating = false
                }
                return
            }
            
            // Get the saved configuration with the real ID
            guard let savedConfiguration = configurationService.configurations.first else {
                print("🧪 [ONBOARDING_TEST] ❌ Configuration not found after saving")
                await MainActor.run {
                    validationResult = .failed("Configuration not found after saving")
                    data.testCompletedSuccessfully = false
                    isValidating = false
                }
                return
            }
            
            tempConfigurationId = savedConfiguration.id
            print("🧪 [ONBOARDING_TEST] ✅ Configuration saved with ID: \(tempConfigurationId!)")
            
            // Step 3: Authenticate using the provided credentials
            print("🧪 [ONBOARDING_TEST] Step 2: Authenticating with Oracle...")
            let tokenService = BIAPITokenService()
            let authSuccess = await tokenService.authenticateAndCreateToken(
                for: savedConfiguration,
                username: data.oracleUsername,
                password: data.oraclePassword
            )
            
            if !authSuccess {
                let errorMsg = tokenService.errorMessage ?? "Authentication failed"
                print("🧪 [ONBOARDING_TEST] ❌ Authentication failed: \(errorMsg)")
                
                // Clean up: delete the temporary configuration
                await cleanupTempConfiguration(configurationId: tempConfigurationId!)
                
                await MainActor.run {
                    validationResult = .failed("Authentication failed: \(errorMsg)")
                    data.testCompletedSuccessfully = false
                    isValidating = false
                }
                return
            }
            
            guard let token = tokenService.currentToken else {
                print("🧪 [ONBOARDING_TEST] ❌ No token received after authentication")
                
                // Clean up: delete the temporary configuration
                await cleanupTempConfiguration(configurationId: tempConfigurationId!)
                
                await MainActor.run {
                    validationResult = .failed("No access token received after authentication")
                    data.testCompletedSuccessfully = false
                    isValidating = false
                }
                return
            }
            
            print("🧪 [ONBOARDING_TEST] ✅ Authentication successful, token received")
            
            // Step 4: Test the getLocationDimensions endpoint
            print("🧪 [ONBOARDING_TEST] Step 3: Testing getLocationDimensions endpoint...")
            let testResult = try await performLocationDimensionsTest(
                configuration: savedConfiguration,
                token: token,
                locRef: data.defaultLocRef
            )
            
            print("🧪 [ONBOARDING_TEST] ✅ Test completed: \(testResult.message)")
            
            if testResult.success {
                // Test successful - keep the configuration
                print("🧪 [ONBOARDING_TEST] ✅ Test successful - configuration will be kept")
                await MainActor.run {
                    validationResult = .success
                    data.testCompletedSuccessfully = true
                    isValidating = false
                }
            } else {
                // Test failed - clean up the temporary configuration
                print("🧪 [ONBOARDING_TEST] ❌ Test failed - cleaning up temporary configuration")
                await cleanupTempConfiguration(configurationId: tempConfigurationId!)
                
                await MainActor.run {
                    validationResult = .failed(testResult.message)
                    data.testCompletedSuccessfully = false
                    isValidating = false
                }
            }
            
        } catch {
            print("🧪 [ONBOARDING_TEST] ❌ Test failed with error: \(error.localizedDescription)")
            
            // Clean up: delete the temporary configuration if it was created
            if let configId = tempConfigurationId {
                await cleanupTempConfiguration(configurationId: configId)
            }
            
            await MainActor.run {
                validationResult = .failed("Test failed: \(error.localizedDescription)")
                data.testCompletedSuccessfully = false
                isValidating = false
            }
        }
    }
    
    private func cleanupTempConfiguration(configurationId: UUID) async {
        print("🧹 [ONBOARDING_TEST] Cleaning up temporary configuration: \(configurationId)")
        
        do {
            let supabase = SupabaseConfig.createClient()
            try await supabase
                .from("biapi_configurations")
                .delete()
                .eq("id", value: configurationId)
                .execute()
            
            print("🧹 [ONBOARDING_TEST] ✅ Temporary configuration deleted")
        } catch {
            print("🧹 [ONBOARDING_TEST] ❌ Failed to delete temporary configuration: \(error)")
        }
    }
    
    private func performLocationDimensionsTest(
        configuration: BIAPIConfiguration,
        token: BIAPIToken,
        locRef: String
    ) async throws -> (success: Bool, message: String) {
        
        let urlString = "\(configuration.baseURL)/bi/v1/\(configuration.orgIdentifier)/getLocationDimensions"
        
        guard let url = URL(string: urlString) else {
            throw URLError(.badURL)
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token.accessToken)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 30.0
        
        // Create request body with locRef
        var requestBody: [String: Any] = [:]
        if !locRef.isEmpty {
            requestBody["locRef"] = locRef
        }
        
        // Add field filtering to get a clean response
        requestBody["include"] = "locations.locRef,locations.name,locations.active,locations.tz,locations.curr,curUTC"
        
        let jsonData = try JSONSerialization.data(withJSONObject: requestBody, options: [])
        request.httpBody = jsonData
        
        print("🧪 [ONBOARDING_TEST] Request URL: \(urlString)")
        print("🧪 [ONBOARDING_TEST] Request body: \(String(data: jsonData, encoding: .utf8) ?? "N/A")")
        
        let (data, response) = try await URLSession.shared.data(for: request)
        
        // Log response for debugging
        if let responseString = String(data: data, encoding: .utf8) {
            print("🧪 [ONBOARDING_TEST] Response: \(responseString)")
        }
        
        if let httpResponse = response as? HTTPURLResponse {
            switch httpResponse.statusCode {
            case 200:
                // Try to parse JSON to verify it's valid
                do {
                    let json = try JSONSerialization.jsonObject(with: data, options: [])
                    if let jsonDict = json as? [String: Any] {
                        let locations = jsonDict["locations"] as? [[String: Any]] ?? []
                        return (true, "✅ Configuration valid! Received \(locations.count) location(s) from API")
                    } else {
                        return (true, "✅ Configuration valid! API responded with valid JSON")
                    }
                } catch {
                    return (true, "✅ Configuration valid! API responded (JSON parsing failed but HTTP 200)")
                }
            case 401:
                return (false, "❌ Authentication failed - check Oracle credentials")
            case 403:
                return (false, "❌ Access denied - check organization permissions")
            case 404:
                return (false, "❌ Endpoint not found - check BIAPI URL and organization ID")
            case 500...599:
                return (false, "❌ Server error (\(httpResponse.statusCode)) - check Oracle BI server")
            default:
                return (false, "❌ HTTP \(httpResponse.statusCode) - unexpected response")
            }
        }
        
        return (false, "❌ Invalid response from server")
    }
}

// MARK: - Supporting Components

struct StepHeaderView: View {
    let step: OnboardingStep
    let cyanColor: Color
    let lightGray: Color
    
    var body: some View {
        VStack(spacing: 12) {
            // Step icon
            ZStack {
                Circle()
                    .fill(cyanColor.opacity(0.1))
                    .frame(width: 60, height: 60)
                    .overlay(
                        Circle()
                            .stroke(cyanColor.opacity(0.3), lineWidth: 2)
                    )
                
                Image(systemName: step.iconName)
                    .font(.system(size: 24, weight: .medium))
                    .foregroundColor(cyanColor)
            }
            
            // Step title and description
            VStack(spacing: 4) {
                Text(step.title)
                    .font(.title2)
                    .fontWeight(.bold)
                    .foregroundColor(.white)
                
                Text(step.description)
                    .font(.body)
                    .foregroundColor(lightGray)
                    .multilineTextAlignment(.center)
            }
        }
    }
}

struct TechFormField: View {
    let label: String
    let placeholder: String
    @Binding var text: String
    let cyanColor: Color
    let lightGray: Color
    let darkCard: Color
    var keyboardType: UIKeyboardType = .default
    let helpText: String?
    
    init(label: String, placeholder: String, text: Binding<String>, cyanColor: Color, lightGray: Color, darkCard: Color, keyboardType: UIKeyboardType = .default, helpText: String? = nil) {
        self.label = label
        self.placeholder = placeholder
        self._text = text
        self.cyanColor = cyanColor
        self.lightGray = lightGray
        self.darkCard = darkCard
        self.keyboardType = keyboardType
        self.helpText = helpText
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.caption)
                .fontWeight(.medium)
                .foregroundColor(lightGray)
            
            TextField(placeholder, text: $text)
                .keyboardType(keyboardType)
                .autocapitalization(.none)
                .autocorrectionDisabled()
                .padding(12)
                .background(darkCard.opacity(0.3))
                .cornerRadius(12)
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(cyanColor.opacity(0.2), lineWidth: 1)
                )
                .foregroundColor(.white)
            
            if let helpText = helpText {
                Text(helpText)
                    .font(.caption2)
                    .foregroundColor(lightGray.opacity(0.7))
            }
        }
    }
}

struct TechSectionCard<Content: View>: View {
    let title: String
    let cyanColor: Color
    let darkCard: Color
    @ViewBuilder let content: Content
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title)
                .font(.headline)
                .fontWeight(.semibold)
                .foregroundColor(.white)
            
            content
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(darkCard.opacity(0.6))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(cyanColor.opacity(0.2), lineWidth: 1)
                )
        )
    }
}

struct TechErrorCard: View {
    let errors: [String]
    let cyanColor: Color
    let darkCard: Color
    
    private let errorRed = Color(red: 1.0, green: 0.3, blue: 0.3)
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(errorRed)
                    .font(.caption)
                
                Text("Please fix the following issues:")
                    .font(.caption)
                    .fontWeight(.medium)
                    .foregroundColor(errorRed)
            }
            
            ForEach(errors, id: \.self) { error in
                HStack(spacing: 8) {
                    Circle()
                        .fill(errorRed)
                        .frame(width: 4, height: 4)
                    
                    Text(error)
                        .font(.caption2)
                        .foregroundColor(.white)
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(darkCard.opacity(0.8))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(errorRed.opacity(0.3), lineWidth: 1)
                )
        )
    }
}

struct TechSuccessCard: View {
    let message: String
    let cyanColor: Color
    let darkCard: Color
    
    private let successGreen = Color(red: 0.2, green: 0.8, blue: 0.2)
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(successGreen)
                    .font(.caption)
                
                Text("Success!")
                    .font(.caption)
                    .fontWeight(.medium)
                    .foregroundColor(successGreen)
            }
            
            Text(message)
                .font(.caption2)
                .foregroundColor(.white)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(darkCard.opacity(0.8))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(successGreen.opacity(0.3), lineWidth: 1)
                )
        )
    }
}

struct ConfigSummaryRow: View {
    let icon: String
    let label: String
    let value: String
    let cyanColor: Color
    let lightGray: Color
    
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(cyanColor)
                .frame(width: 20)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.caption)
                    .foregroundColor(lightGray.opacity(0.7))
                
                Text(value.isEmpty ? "Not set" : value)
                    .font(.caption)
                    .fontWeight(.medium)
                    .foregroundColor(value.isEmpty ? lightGray.opacity(0.5) : .white)
            }
            
            Spacer()
        }
    }
}