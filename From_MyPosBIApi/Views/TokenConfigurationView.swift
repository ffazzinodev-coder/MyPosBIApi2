import SwiftUI
import Supabase

struct TokenConfigurationView: View {
    let configuration: BIAPIConfiguration?
    let configurationService: BIAPIConfigurationService
    let authManager: AuthManager
    let userProfileService: UserProfileService
    
    @Environment(\.dismiss) private var dismiss
    
    @State private var configurationName = ""
    @State private var baseURL = ""
    @State private var orgIdentifier = ""
    @State private var authURL = ""
    @State private var clientId = ""
    @State private var clientSecret = ""
    @State private var isActive = false
    @State private var isLoading = false
    @State private var isTesting = false
    @State private var errorMessage: String?
    @State private var validationErrors: [String] = []
    @State private var testResult: (success: Bool, message: String)?
    
    // Oracle credentials
    @State private var oracleUsername = ""
    @State private var oraclePassword = ""
    @State private var saveCredentials = false
    
    // API Configuration Parameters
    @State private var locRefBlacklist = ""
    @State private var defaultLocRef = ""
    
    private var isEditing: Bool {
        configuration != nil
    }
    
    /// Verifica se l'utente può modificare le configurazioni principali
    /// Solo gli admin possono modificare i campi di connessione core
    /// Tutti possono modificare: location blacklist, active toggle, oracle password
    private var canEditMainFields: Bool {
        return userProfileService.isAdmin
    }
    
    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Configuration Name")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    TextField("Enter configuration name", text: $configurationName)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .accessibilityLabel("Configuration Name")
                        .disabled(!canEditMainFields)
                        .opacity(canEditMainFields ? 1.0 : 0.6)
                }
                
                VStack(alignment: .leading, spacing: 4) {
                    Text("Base URL")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    TextField("https://your-server.com", text: $baseURL)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .keyboardType(.URL)
                        .autocapitalization(.none)
                        .autocorrectionDisabled()
                        .accessibilityLabel("Base URL")
                        .disabled(!canEditMainFields)
                        .opacity(canEditMainFields ? 1.0 : 0.6)
                }
                
                VStack(alignment: .leading, spacing: 4) {
                    Text("Organization Identifier")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    TextField("Enter organization ID", text: $orgIdentifier)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .autocapitalization(.none)
                        .autocorrectionDisabled()
                        .accessibilityLabel("Organization Identifier")
                        .disabled(!canEditMainFields)
                        .opacity(canEditMainFields ? 1.0 : 0.6)
                }
                
                Toggle("Set as Active Configuration", isOn: $isActive)
                    .tint(.blue)
                
                VStack(alignment: .leading, spacing: 4) {
                    Text("Location Blacklist")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    TextEditor(text: $locRefBlacklist)
                        .frame(minHeight: 80)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(Color(.systemGray4), lineWidth: 1)
                        )
                        .accessibilityLabel("Location Blacklist")
                    
                    Text("Enter location references or names to exclude (one per line or separated by commas)")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                
                VStack(alignment: .leading, spacing: 4) {
                    Text("Default Location Reference")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    TextField("Enter default location reference", text: $defaultLocRef)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .autocapitalization(.none)
                        .autocorrectionDisabled()
                        .accessibilityLabel("Default Location Reference")
                    
                    Text("Used for generating order types. This location reference will be used to fetch order type definitions.")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                
            } header: {
                Text("Configuration Details")
            } footer: {
                Text("The base URL should be your Oracle BI server URL without the API path. The organization identifier is used to construct the full API endpoint.")
                    .font(.caption)
            }
            
            // OAuth2 Configuration Section
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Authentication URL")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    TextField("https://auth-server.com", text: $authURL)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .keyboardType(.URL)
                        .autocapitalization(.none)
                        .autocorrectionDisabled()
                        .accessibilityLabel("Authentication URL")
                        .disabled(!canEditMainFields)
                        .opacity(canEditMainFields ? 1.0 : 0.6)
                }
                
                VStack(alignment: .leading, spacing: 4) {
                    Text("Client ID")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    TextField("Enter OAuth2 client ID", text: $clientId)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .autocapitalization(.none)
                        .autocorrectionDisabled()
                        .accessibilityLabel("Client ID")
                        .disabled(!canEditMainFields)
                        .opacity(canEditMainFields ? 1.0 : 0.6)
                }
                
                VStack(alignment: .leading, spacing: 4) {
                    Text("Client Secret (Optional)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    SecureField("Enter OAuth2 client secret", text: $clientSecret)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .autocapitalization(.none)
                        .autocorrectionDisabled()
                        .accessibilityLabel("Client Secret")
                        .disabled(!canEditMainFields)
                        .opacity(canEditMainFields ? 1.0 : 0.6)
                }
                
            } header: {
                Text("OAuth2 Authentication")
            } footer: {
                Text("These credentials are used for OAuth2 authentication. The authentication URL should point to your OAuth2 token endpoint.")
                    .font(.caption)
            }
            
            // Oracle Credentials Section
            Section {
                Toggle("Save Oracle Credentials", isOn: $saveCredentials)
                    .tint(.blue)
                    .disabled(!canEditMainFields)
                    .opacity(canEditMainFields ? 1.0 : 0.6)
                
                if saveCredentials {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Oracle Username")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        
                        TextField("Enter Oracle username", text: $oracleUsername)
                            .textFieldStyle(RoundedBorderTextFieldStyle())
                            .autocapitalization(.none)
                            .autocorrectionDisabled()
                            .accessibilityLabel("Oracle Username")
                            .disabled(!canEditMainFields)
                            .opacity(canEditMainFields ? 1.0 : 0.6)
                    }
                    
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Oracle Password")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        
                        SecureField("Enter Oracle password", text: $oraclePassword)
                            .textFieldStyle(RoundedBorderTextFieldStyle())
                            .accessibilityLabel("Oracle Password")
                    }
                }
            } header: {
                Text("Oracle User Credentials")
            } footer: {
                Text("Save your Oracle username and password to automatically authenticate when creating tokens. Credentials are encrypted and stored securely per user.")
                    .font(.caption)
            }
            
            // URL Preview Section
            if !baseURL.isEmpty && !orgIdentifier.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("API Endpoint Preview")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        
                        Text(constructFullURL())
                            .font(.caption)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color(.systemGray6))
                            .cornerRadius(8)
                            .textSelection(.enabled)
                    }
                } header: {
                    Text("Preview")
                }
            }
            
            // Test Connection Section
            if canTestConnection {
                Section {
                    Button(action: testConnection) {
                        HStack {
                            if isTesting {
                                ProgressView()
                                    .scaleEffect(0.9)
                            } else {
                                Image(systemName: "antenna.radiowaves.left.and.right")
                            }
                            
                            Text("Test Connection")
                                .fontWeight(.medium)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                    }
                    .disabled(isTesting || !isFormValid)
                    .buttonStyle(.bordered)
                    .tint(.blue)
                    
                    if let result = testResult {
                        HStack {
                            Image(systemName: result.success ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundColor(result.success ? .green : .red)
                            
                            Text(result.message)
                                .font(.caption)
                            
                            Spacer()
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    Text("Connectivity")
                } footer: {
                    Text("Test the connection to verify your configuration is correct.")
                }
            }
            
            // Validation Errors
            if !validationErrors.isEmpty {
                Section {
                    ForEach(validationErrors, id: \.self) { error in
                        HStack {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(.red)
                                .font(.caption)
                            
                            Text(error)
                                .font(.caption)
                                .foregroundColor(.red)
                        }
                    }
                } header: {
                    Text("Validation Errors")
                        .foregroundColor(.red)
                }
            }
        }
        .navigationTitle(isEditing ? "Edit Configuration" : "New Configuration")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button("Cancel") {
                    dismiss()
                }
            }
            
            ToolbarItem(placement: .navigationBarTrailing) {
                Button(isEditing ? "Update" : "Save") {
                    Task {
                        await saveConfiguration()
                    }
                }
                .disabled(!isFormValid || isLoading)
                .fontWeight(.semibold)
            }
        }
        .onAppear {
            loadConfiguration()
        }
        .onChange(of: configurationName) { _, _ in validateForm() }
        .onChange(of: baseURL) { _, _ in validateForm() }
        .onChange(of: orgIdentifier) { _, _ in validateForm() }
        .onChange(of: authURL) { _, _ in validateForm() }
        .onChange(of: clientId) { _, _ in validateForm() }
        .onChange(of: defaultLocRef) { _, _ in validateForm() }
        .alert("Error", isPresented: .constant(errorMessage != nil)) {
            Button("OK") {
                errorMessage = nil
            }
        } message: {
            Text(errorMessage ?? "")
        }
        .overlay {
            if isLoading {
                ProgressView("Saving configuration...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.systemBackground).opacity(0.8))
            }
        }
    }
    
    // MARK: - Computed Properties
    
    private var isFormValid: Bool {
        validationErrors.isEmpty &&
        !configurationName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !orgIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !authURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !clientId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    
    private var canTestConnection: Bool {
        !baseURL.isEmpty && !orgIdentifier.isEmpty && URL(string: baseURL) != nil
    }
    
    // MARK: - Methods
    
    private func loadConfiguration() {
        guard let config = configuration else { return }
        
        configurationName = config.configurationName
        baseURL = config.baseURL
        orgIdentifier = config.orgIdentifier
        authURL = config.authURL
        clientId = config.clientId
        clientSecret = config.clientSecret ?? ""
        isActive = config.isActive
        
        // Load Oracle credentials
        oracleUsername = config.oracleUsername ?? ""
        oraclePassword = config.oraclePassword ?? ""
        saveCredentials = config.oracleUsername != nil || config.oraclePassword != nil
        
        // Load API configuration parameters
        locRefBlacklist = config.locRefBlacklist.joined(separator: "\n")
        defaultLocRef = config.defaultLocRef ?? ""
        
        validateForm()
    }
    
    private func validateForm() {
        // Clear test result when form changes
        testResult = nil
        
        let testConfig: BIAPIConfiguration
        
        let userId = authManager.currentUser?.id.uuidString
        let credentials = saveCredentials ? (
            username: oracleUsername.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : oracleUsername.trimmingCharacters(in: .whitespacesAndNewlines),
            password: oraclePassword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : oraclePassword.trimmingCharacters(in: .whitespacesAndNewlines)
        ) : (username: nil, password: nil)
        
        if let existingConfig = configuration {
            // For editing, preserve the original ID to avoid "duplicate name" errors
            testConfig = BIAPIConfiguration(
                id: existingConfig.id,
                configurationName: configurationName.trimmingCharacters(in: .whitespacesAndNewlines),
                baseURL: baseURL.trimmingCharacters(in: .whitespacesAndNewlines),
                orgIdentifier: orgIdentifier.trimmingCharacters(in: .whitespacesAndNewlines),
                authURL: authURL.trimmingCharacters(in: .whitespacesAndNewlines),
                clientId: clientId.trimmingCharacters(in: .whitespacesAndNewlines),
                clientSecret: clientSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : clientSecret.trimmingCharacters(in: .whitespacesAndNewlines),
                isActive: isActive,
                createdAt: existingConfig.createdAt,
                userId: userId,
                oracleUsername: credentials.username,
                oraclePassword: credentials.password,
                locRefBlacklist: parseBlacklist(locRefBlacklist),
                defaultLocRef: defaultLocRef.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : defaultLocRef.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        } else {
            // For new configurations, use the standard initializer
            testConfig = BIAPIConfiguration(
                configurationName: configurationName.trimmingCharacters(in: .whitespacesAndNewlines),
                baseURL: baseURL.trimmingCharacters(in: .whitespacesAndNewlines),
                orgIdentifier: orgIdentifier.trimmingCharacters(in: .whitespacesAndNewlines),
                authURL: authURL.trimmingCharacters(in: .whitespacesAndNewlines),
                clientId: clientId.trimmingCharacters(in: .whitespacesAndNewlines),
                clientSecret: clientSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : clientSecret.trimmingCharacters(in: .whitespacesAndNewlines),
                isActive: isActive,
                userId: userId,
                oracleUsername: credentials.username,
                oraclePassword: credentials.password,
                locRefBlacklist: parseBlacklist(locRefBlacklist),
                defaultLocRef: defaultLocRef.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : defaultLocRef.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
        
        let validation = configurationService.validateConfiguration(testConfig)
        validationErrors = validation.errors
    }
    
    private func constructFullURL() -> String {
        let cleanBaseURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let cleanOrgId = orgIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        
        return "\(cleanBaseURL)/bi/v1/\(cleanOrgId)"
    }
    
    private func testConnection() {
        guard canTestConnection else { return }
        
        isTesting = true
        testResult = nil
        
        let testConfig = BIAPIConfiguration(
            configurationName: configurationName.trimmingCharacters(in: .whitespacesAndNewlines),
            baseURL: baseURL.trimmingCharacters(in: .whitespacesAndNewlines),
            orgIdentifier: orgIdentifier.trimmingCharacters(in: .whitespacesAndNewlines),
            authURL: authURL.trimmingCharacters(in: .whitespacesAndNewlines),
            clientId: clientId.trimmingCharacters(in: .whitespacesAndNewlines),
            clientSecret: clientSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : clientSecret.trimmingCharacters(in: .whitespacesAndNewlines),
            isActive: isActive,
            locRefBlacklist: parseBlacklist(locRefBlacklist)
        )
        
        Task {
            let result = await configurationService.testConfiguration(testConfig)
            
            await MainActor.run {
                testResult = result
                isTesting = false
            }
        }
    }
    
    private func saveConfiguration() async {
        guard isFormValid else { return }
        
        isLoading = true
        errorMessage = nil
        
        let userId = authManager.currentUser?.id.uuidString
        let credentials = saveCredentials ? (
            username: oracleUsername.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : oracleUsername.trimmingCharacters(in: .whitespacesAndNewlines),
            password: oraclePassword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : oraclePassword.trimmingCharacters(in: .whitespacesAndNewlines)
        ) : (username: nil, password: nil)
        
        let newConfig = BIAPIConfiguration(
            configurationName: configurationName.trimmingCharacters(in: .whitespacesAndNewlines),
            baseURL: baseURL.trimmingCharacters(in: .whitespacesAndNewlines),
            orgIdentifier: orgIdentifier.trimmingCharacters(in: .whitespacesAndNewlines),
            authURL: authURL.trimmingCharacters(in: .whitespacesAndNewlines),
            clientId: clientId.trimmingCharacters(in: .whitespacesAndNewlines),
            clientSecret: clientSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : clientSecret.trimmingCharacters(in: .whitespacesAndNewlines),
            isActive: isActive,
            userId: userId,
            oracleUsername: credentials.username,
            oraclePassword: credentials.password,
            locRefBlacklist: parseBlacklist(locRefBlacklist)
        )
        
        let success: Bool
        
        if let existingConfig = configuration {
            // Update existing configuration - preserve ID and createdAt
            let updatedConfig = BIAPIConfiguration(
                id: existingConfig.id,
                configurationName: configurationName.trimmingCharacters(in: .whitespacesAndNewlines),
                baseURL: baseURL.trimmingCharacters(in: .whitespacesAndNewlines),
                orgIdentifier: orgIdentifier.trimmingCharacters(in: .whitespacesAndNewlines),
                authURL: authURL.trimmingCharacters(in: .whitespacesAndNewlines),
                clientId: clientId.trimmingCharacters(in: .whitespacesAndNewlines),
                clientSecret: clientSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : clientSecret.trimmingCharacters(in: .whitespacesAndNewlines),
                isActive: isActive,
                createdAt: existingConfig.createdAt,
                userId: userId,
                oracleUsername: credentials.username,
                oraclePassword: credentials.password,
                locRefBlacklist: parseBlacklist(locRefBlacklist),
                defaultLocRef: defaultLocRef.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : defaultLocRef.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            success = await configurationService.updateConfiguration(updatedConfig)
        } else {
            // Create new configuration
            success = await configurationService.saveConfiguration(newConfig)
        }
        
        if success {
            dismiss()
        } else {
            errorMessage = configurationService.errorMessage ?? "Failed to save configuration"
        }
        
        isLoading = false
    }
    
    // MARK: - Helper Methods
    
    private func parseBlacklist(_ text: String) -> [String] {
        let lines = text.components(separatedBy: .newlines)
        let items = lines.flatMap { line in
            line.components(separatedBy: ",")
        }
        return items
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}

