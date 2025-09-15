import SwiftUI

struct TokenAuthenticationView: View {
    let configuration: BIAPIConfiguration
    let tokenService: BIAPITokenService
    
    @Environment(\.dismiss) private var dismiss
    
    @State private var username = ""
    @State private var password = ""
    @State private var accessToken = ""
    @State private var refreshToken = ""
    @State private var expiresInHours: Double = 1.0
    @State private var authMethod: AuthMethod = .credentials
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showPassword = false
    
    enum AuthMethod: String, CaseIterable {
        case credentials = "Username & Password"
        case token = "Manual Token Entry"
        
        var description: String {
            switch self {
            case .credentials:
                return "Authenticate using username and password"
            case .token:
                return "Manually enter access and refresh tokens"
            }
        }
    }
    
    var body: some View {
        Form {
            // Configuration Info
            Section {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Configuration")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        
                        Text(configuration.configurationName)
                            .font(.headline)
                            .fontWeight(.medium)
                    }
                    
                    Spacer()
                    
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("Endpoint")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        
                        Text(configuration.orgIdentifier)
                            .font(.caption)
                            .fontWeight(.medium)
                    }
                }
            }
            
            // Authentication Method Selection
            Section {
                Picker("Authentication Method", selection: $authMethod) {
                    ForEach(AuthMethod.allCases, id: \.self) { method in
                        Text(method.rawValue).tag(method)
                    }
                }
                .pickerStyle(.segmented)
                
                Text(authMethod.description)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.top, 4)
                
            } header: {
                Text("Authentication Method")
            }
            
            // Authentication Form
            Group {
                if authMethod == .credentials {
                    credentialsSection
                } else {
                    tokenSection
                }
            }
            
            // Token Expiration
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Token Expiration")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        
                        Spacer()
                        
                        Text("\(Int(expiresInHours)) hour\(expiresInHours == 1 ? "" : "s")")
                            .font(.caption)
                            .fontWeight(.medium)
                    }
                    
                    Slider(value: $expiresInHours, in: 0.5...24, step: 0.5) {
                        Text("Hours")
                    }
                    .tint(.blue)
                }
            } header: {
                Text("Token Validity")
            } footer: {
                Text("Set how long the token should remain valid. Tokens will automatically expire after this time.")
            }
            
            // Action Button
            Section {
                Button(action: authenticate) {
                    HStack {
                        if isLoading {
                            ProgressView()
                                .scaleEffect(0.9)
                        } else {
                            Image(systemName: authMethod == .credentials ? "person.badge.key" : "key.fill")
                        }
                        
                        Text(authMethod == .credentials ? "Authenticate" : "Save Token")
                            .fontWeight(.medium)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
                .disabled(!isFormValid || isLoading)
                .buttonStyle(.borderedProminent)
                .tint(.blue)
                
            } footer: {
                if authMethod == .credentials {
                    Text("Your credentials will be used to obtain access and refresh tokens from the authentication server.")
                } else {
                    Text("Manually entered tokens will be stored securely and used for API authentication.")
                }
            }
        }
        .navigationTitle("Add Token")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button("Cancel") {
                    dismiss()
                }
            }
        }
        .alert("Error", isPresented: .constant(errorMessage != nil)) {
            Button("OK") {
                errorMessage = nil
            }
        } message: {
            Text(errorMessage ?? "")
        }
        .overlay {
            if isLoading {
                LoadingOverlay(message: authMethod == .credentials ? "Authenticating..." : "Saving token...")
            }
        }
    }
    
    // MARK: - Form Sections
    
    private var credentialsSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text("Username")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                TextField("Enter username", text: $username)
                    .textFieldStyle(RoundedBorderTextFieldStyle())
                    .autocapitalization(.none)
                    .autocorrectionDisabled()
                    .accessibilityLabel("Username")
            }
            
            VStack(alignment: .leading, spacing: 4) {
                Text("Password")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                HStack {
                    Group {
                        if showPassword {
                            TextField("Enter password", text: $password)
                        } else {
                            SecureField("Enter password", text: $password)
                        }
                    }
                    .textFieldStyle(RoundedBorderTextFieldStyle())
                    .accessibilityLabel("Password")
                    
                    Button(action: {
                        showPassword.toggle()
                    }) {
                        Image(systemName: showPassword ? "eye.slash" : "eye")
                            .foregroundColor(.secondary)
                    }
                    .accessibilityLabel(showPassword ? "Hide password" : "Show password")
                }
            }
            
        } header: {
            Text("Credentials")
        } footer: {
            Text("Your credentials are used only for authentication and are not stored.")
        }
    }
    
    private var tokenSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text("Access Token")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                TextField("Enter access token", text: $accessToken, axis: .vertical)
                    .textFieldStyle(RoundedBorderTextFieldStyle())
                    .lineLimit(3...6)
                    .font(.caption)
                    .accessibilityLabel("Access Token")
            }
            
            VStack(alignment: .leading, spacing: 4) {
                Text("Refresh Token (Optional)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                TextField("Enter refresh token", text: $refreshToken, axis: .vertical)
                    .textFieldStyle(RoundedBorderTextFieldStyle())
                    .lineLimit(2...4)
                    .font(.caption)
                    .accessibilityLabel("Refresh Token")
            }
            
        } header: {
            Text("Token Details")
        } footer: {
            Text("The refresh token is optional but recommended for automatic token renewal.")
        }
    }
    
    // MARK: - Computed Properties
    
    private var isFormValid: Bool {
        switch authMethod {
        case .credentials:
            return !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                   !password.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .token:
            return !accessToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }
    
    // MARK: - Actions
    
    private func authenticate() {
        Task {
            isLoading = true
            errorMessage = nil
            
            let success: Bool
            
            switch authMethod {
            case .credentials:
                success = await tokenService.authenticateAndCreateToken(
                    for: configuration,
                    username: username.trimmingCharacters(in: .whitespacesAndNewlines),
                    password: password
                )
                
            case .token:
                let expirationDate = Date().addingTimeInterval(expiresInHours * 3600)
                let newToken = BIAPIToken(
                    configurationId: configuration.id,
                    accessToken: accessToken.trimmingCharacters(in: .whitespacesAndNewlines),
                    refreshToken: refreshToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : refreshToken.trimmingCharacters(in: .whitespacesAndNewlines),
                    expiresAt: expirationDate
                )
                
                success = await tokenService.saveToken(newToken)
            }
            
            if success {
                dismiss()
            } else {
                errorMessage = tokenService.errorMessage ?? "Authentication failed"
            }
            
            isLoading = false
        }
    }
}

// MARK: - Supporting Views

struct LoadingOverlay: View {
    let message: String
    
    var body: some View {
        ZStack {
            Color.black.opacity(0.3)
                .ignoresSafeArea()
            
            VStack(spacing: 16) {
                ProgressView()
                    .scaleEffect(1.2)
                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
                
                Text(message)
                    .font(.headline)
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
            }
            .padding(24)
            .background(Color.black.opacity(0.8))
            .cornerRadius(16)
        }
    }
}

