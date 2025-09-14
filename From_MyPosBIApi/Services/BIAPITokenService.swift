import Foundation
import Supabase
import CryptoKit

/// Service for managing BI API tokens and authentication
@MainActor
class BIAPITokenService: ObservableObject {
    @Published var tokens: [BIAPIToken] = []
    @Published var currentToken: BIAPIToken?
    @Published var isLoading = false
    @Published var isRefreshing = false
    @Published var errorMessage: String?
    
    private let supabase = SupabaseConfig.createClient()
    
    // MARK: - OpenID Connect PKCE Flow
    
    /// Authenticate using Oracle OpenID Connect PKCE flow (based on working implementation)
    func authenticateAndCreateToken(for configuration: BIAPIConfiguration, username: String, password: String) async -> Bool {
        isRefreshing = true
        errorMessage = nil
        
        print("🔐 [ORACLE OIDC] Starting Oracle OpenID Connect PKCE authentication...")
        print("🔐 [ORACLE OIDC] Configuration: \(configuration.configurationName)")
        print("🔐 [ORACLE OIDC] Base URL: \(configuration.baseURL)")
        print("🔐 [ORACLE OIDC] Auth URL: \(configuration.authURL)")
        print("🔐 [ORACLE OIDC] Client ID: \(configuration.clientId)")
        print("🔐 [ORACLE OIDC] Username: \(username)")
        
        do {
            let session = URLSession.shared
            
            // Step 1: Generate code_verifier and code_challenge
            let codeVerifierData = (0..<32).map { _ in UInt8.random(in: 0...255) }
            let codeVerifier = Data(codeVerifierData).base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
            let codeChallengeData = SHA256.hash(data: Data(codeVerifier.utf8))
            let codeChallenge = Data(codeChallengeData).base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
            
            print("🔐 [ORACLE OIDC] Code Verifier: \(codeVerifier)")
            print("🔐 [ORACLE OIDC] Code Challenge: \(codeChallenge)")
            
            // Step 2: GET /authorize
            var components = URLComponents(string: "\(configuration.authURL)/oidc-provider/v1/oauth2/authorize")!
            components.queryItems = [
                URLQueryItem(name: "response_type", value: "code"),
                URLQueryItem(name: "client_id", value: configuration.clientId),
                URLQueryItem(name: "scope", value: "openid"),
                URLQueryItem(name: "redirect_uri", value: "apiaccount://callback"),
                URLQueryItem(name: "code_challenge", value: codeChallenge),
                URLQueryItem(name: "code_challenge_method", value: "S256")
            ]
            
            print("🔐 [ORACLE OIDC] Authorization URL: \(components.url?.absoluteString ?? "")")
            
            var authRequest = URLRequest(url: components.url!)
            authRequest.httpMethod = "GET"
            
            let (_, _) = try await session.data(for: authRequest)
            guard let cookies = HTTPCookieStorage.shared.cookies else {
                errorMessage = "No cookies received from authorize."
                print("🔐 [ORACLE OIDC] ❌ No cookies received from authorize")
                isRefreshing = false
                return false
            }
            
            print("🔐 [ORACLE OIDC] ✅ Authorization successful, received \(cookies.count) cookies")
            
            // Step 3: POST /signin
            var signinRequest = URLRequest(url: URL(string: "\(configuration.authURL)/oidc-provider/v1/oauth2/signin")!)
            signinRequest.httpMethod = "POST"
            signinRequest.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            let signinBody = "username=\(username)&password=\(password)&orgname=\(configuration.orgIdentifier)"
            signinRequest.httpBody = signinBody.data(using: .utf8)
            
            print("🔐 [ORACLE OIDC] Sign-in URL: \(signinRequest.url?.absoluteString ?? "")")
            print("🔐 [ORACLE OIDC] Sign-in body: \(signinBody)")
            
            for cookie in cookies {
                HTTPCookieStorage.shared.setCookie(cookie)
            }
            
            let (signinData, signinResponse) = try await session.data(for: signinRequest)
            
            if let httpResponse = signinResponse as? HTTPURLResponse {
                print("🔐 [ORACLE OIDC] Sign-in Status: \(httpResponse.statusCode)")
            }
            
            guard let json = try JSONSerialization.jsonObject(with: signinData) as? [String: Any] else {
                errorMessage = "Invalid response during sign-in."
                print("🔐 [ORACLE OIDC] ❌ Invalid response during sign-in")
                isRefreshing = false
                return false
            }
            
            print("🔐 [ORACLE OIDC] Sign-in response: \(json)")
            
            if let nextOp = json["nextOp"] as? String, nextOp == "expired" {
                let errorMsg = json["error"] as? String ?? "Password expired. Please reset it."
                errorMessage = "❌ \(errorMsg)"
                print("🔐 [ORACLE OIDC] ❌ Password expired: \(errorMsg)")
                isRefreshing = false
                return false
            }
            
            if let success = json["success"] as? Bool, success == false,
               let errorMsg = json["message"] as? String ?? json["error"] as? String {
                errorMessage = "❌ \(errorMsg)"
                print("🔐 [ORACLE OIDC] ❌ Sign-in failed: \(errorMsg)")
                isRefreshing = false
                return false
            }
            
            guard let redirect = json["redirectUrl"] as? String,
                  let code = URLComponents(string: redirect)?.queryItems?.first(where: { $0.name == "code" })?.value else {
                errorMessage = "Signin failed or auth code not found."
                print("🔐 [ORACLE OIDC] ❌ Signin failed or auth code not found")
                isRefreshing = false
                return false
            }
            
            print("🔐 [ORACLE OIDC] ✅ Sign-in successful, auth code: \(code.prefix(20))...")
            
            // Step 4: POST /token
            var tokenRequest = URLRequest(url: URL(string: "\(configuration.authURL)/oidc-provider/v1/oauth2/token")!)
            tokenRequest.httpMethod = "POST"
            tokenRequest.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            let tokenBody = [
                "grant_type=authorization_code",
                "client_id=\(configuration.clientId)",
                "code_verifier=\(codeVerifier)",
                "code=\(code)",
                "redirect_uri=apiaccount://callback",
                "scope=openid"
            ].joined(separator: "&")
            tokenRequest.httpBody = tokenBody.data(using: .utf8)
            
            print("🔐 [ORACLE OIDC] Token URL: \(tokenRequest.url?.absoluteString ?? "")")
            print("🔐 [ORACLE OIDC] Token body: \(tokenBody)")
            
            let (tokenData, tokenResponse) = try await session.data(for: tokenRequest)
            
            if let httpResponse = tokenResponse as? HTTPURLResponse {
                print("🔐 [ORACLE OIDC] Token Status: \(httpResponse.statusCode)")
            }
            
            if let tokenJson = try JSONSerialization.jsonObject(with: tokenData) as? [String: Any] {
                print("🔐 [ORACLE OIDC] Token response: \(tokenJson)")
                
                if let idToken = tokenJson["id_token"] as? String,
                   let refreshToken = tokenJson["refresh_token"] as? String {
                    print("🔐 [ORACLE OIDC] ✅ id_token: \(idToken.prefix(20))...")
                    print("🔐 [ORACLE OIDC] ✅ refresh_token: \(refreshToken.prefix(20))...")
                    
                    // Create and save token
                    let expiresIn = tokenJson["expires_in"] as? Int ?? 3600
                    let expiresAt = Date().addingTimeInterval(TimeInterval(expiresIn))
                    let newToken = BIAPIToken(
                        configurationId: configuration.id,
                        accessToken: idToken, // Oracle uses id_token as access token
                        refreshToken: refreshToken,
                        expiresAt: expiresAt,
                        brandCode: configuration.orgIdentifier, // Auto-populate brand_code with org_identifier
                        userId: configuration.userId // Include user_id from configuration
                    )
                    
                    let success = await saveToken(newToken)
                    
                    if success {
                        currentToken = newToken
                        print("🔐 [ORACLE OIDC] ✅ Token saved successfully!")
                    } else {
                        print("🔐 [ORACLE OIDC] ❌ Failed to save token")
                    }
                    
                    isRefreshing = false
                    return success
                } else {
                    errorMessage = "Token response received, but missing tokens."
                    print("🔐 [ORACLE OIDC] ❌ Token response received, but missing tokens")
                    isRefreshing = false
                    return false
                }
            } else {
                errorMessage = "Invalid token response."
                print("🔐 [ORACLE OIDC] ❌ Invalid token response")
                isRefreshing = false
                return false
            }
            
        } catch {
            errorMessage = "Authentication failed: \(error.localizedDescription)"
            print("🔐 [ORACLE OIDC] ❌ Authentication error: \(error)")
            print("🔐 [ORACLE OIDC] Error details: \(error.localizedDescription)")
            isRefreshing = false
            return false
        }
    }
    

    

    
    // MARK: - Token Management
    
    /// Refresh an existing token using Oracle OpenID Connect refresh flow
    func refreshAuthToken(_ token: BIAPIToken, configuration: BIAPIConfiguration? = nil) async -> Bool {
        print("🔄 [ORACLE OIDC REFRESH] Starting token refresh...")
        
        guard let refreshToken = token.refreshToken else {
            errorMessage = "No refresh token available"
            print("🔄 [ORACLE OIDC REFRESH] ❌ No refresh token available")
            return false
        }
        
        // Use provided configuration or try to find it
        let config: BIAPIConfiguration
        if let providedConfig = configuration {
            config = providedConfig
            print("🔄 [ORACLE OIDC REFRESH] Using provided configuration: \(providedConfig.configurationName)")
        } else {
            guard let foundConfig = getConfigurationForToken(token) else {
                errorMessage = "Configuration not found for token"
                print("🔄 [ORACLE OIDC REFRESH] ❌ Configuration not found for token")
                return false
            }
            config = foundConfig
        }
        
        print("🔄 [ORACLE OIDC REFRESH] Configuration: \(config.configurationName)")
        print("🔄 [ORACLE OIDC REFRESH] Token endpoint: \(config.authURL)/oidc-provider/v1/oauth2/token")
        print("🔄 [ORACLE OIDC REFRESH] Client ID: \(config.clientId)")
        print("🔄 [ORACLE OIDC REFRESH] Refresh token: \(refreshToken.prefix(20))...")
        
        isRefreshing = true
        errorMessage = nil
        
        do {
            let session = URLSession.shared
            var tokenRequest = URLRequest(url: URL(string: "\(config.authURL)/oidc-provider/v1/oauth2/token")!)
            tokenRequest.httpMethod = "POST"
            tokenRequest.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            
            let tokenBody = [
                "grant_type=refresh_token",
                "client_id=\(config.clientId)",
                "refresh_token=\(refreshToken)"
            ].joined(separator: "&")
            
            tokenRequest.httpBody = tokenBody.data(using: .utf8)
            
            print("🔄 [ORACLE OIDC REFRESH] Token URL: \(tokenRequest.url?.absoluteString ?? "")")
            print("🔄 [ORACLE OIDC REFRESH] Token body: \(tokenBody)")
            
            let (tokenData, tokenResponse) = try await session.data(for: tokenRequest)
            
            if let httpResponse = tokenResponse as? HTTPURLResponse {
                print("🔄 [ORACLE OIDC REFRESH] Token Status: \(httpResponse.statusCode)")
            }
            
            if let tokenJson = try JSONSerialization.jsonObject(with: tokenData) as? [String: Any] {
                print("🔄 [ORACLE OIDC REFRESH] Token response: \(tokenJson)")
                
                if let idToken = tokenJson["id_token"] as? String,
                   let refreshToken = tokenJson["refresh_token"] as? String {
                    print("🔄 [ORACLE OIDC REFRESH] ✅ id_token: \(idToken.prefix(20))...")
                    print("🔄 [ORACLE OIDC REFRESH] ✅ refresh_token: \(refreshToken.prefix(20))...")
                    
                    // Update the token
                    let expiresIn = tokenJson["expires_in"] as? Int ?? 3600
                    let expiresAt = Date().addingTimeInterval(TimeInterval(expiresIn))
                    let updatedToken = BIAPIToken(
                        configurationId: token.configurationId,
                        accessToken: idToken, // Oracle uses id_token as access token
                        refreshToken: refreshToken,
                        expiresAt: expiresAt,
                        brandCode: token.brandCode, // Keep existing brand_code
                        userId: token.userId // Keep existing user_id
                    )
                    
                    let success = await saveToken(updatedToken)
                    
                    if success {
                        currentToken = updatedToken
                        print("🔄 [ORACLE OIDC REFRESH] ✅ Token refreshed successfully!")
                    } else {
                        print("🔄 [ORACLE OIDC REFRESH] ❌ Failed to save refreshed token")
                    }
                    
                    isRefreshing = false
                    return success
                } else {
                    // Most providers (including Oracle OIDC) may return only a new id_token without a new refresh_token.
                    if let idToken = tokenJson["id_token"] as? String, !idToken.isEmpty {
                        print("🔄 [ORACLE OIDC REFRESH] ✅ id_token only: \(idToken.prefix(20))...")
                        
                        // Update the token with new id_token but keep existing refresh_token
                        let expiresIn = tokenJson["expires_in"] as? Int ?? 3600
                        let expiresAt = Date().addingTimeInterval(TimeInterval(expiresIn))
                        let updatedToken = BIAPIToken(
                            configurationId: token.configurationId,
                            accessToken: idToken,
                            refreshToken: token.refreshToken, // Keep existing refresh token
                            expiresAt: expiresAt,
                            brandCode: token.brandCode, // Keep existing brand_code
                            userId: token.userId // Keep existing user_id
                        )
                        
                        let success = await saveToken(updatedToken)
                        
                        if success {
                            currentToken = updatedToken
                            print("🔄 [ORACLE OIDC REFRESH] ✅ Token refreshed (id_token only) successfully!")
                        } else {
                            print("🔄 [ORACLE OIDC REFRESH] ❌ Failed to save refreshed token")
                        }
                        
                        isRefreshing = false
                        return success
                    } else if let errorDesc = tokenJson["error_description"] as? String ?? tokenJson["error"] as? String {
                        errorMessage = "❌ Refresh failed: \(errorDesc)"
                        print("🔄 [ORACLE OIDC REFRESH] ❌ Refresh failed: \(errorDesc)")
                        isRefreshing = false
                        return false
                    } else {
                        errorMessage = "⚠️ Refresh succeeded but no token returned."
                        print("🔄 [ORACLE OIDC REFRESH] ⚠️ Refresh succeeded but no token returned")
                        isRefreshing = false
                        return false
                    }
                }
            } else {
                errorMessage = "Invalid token response."
                print("🔄 [ORACLE OIDC REFRESH] ❌ Invalid token response")
                isRefreshing = false
                return false
            }
            
        } catch {
            errorMessage = "Token refresh failed: \(error.localizedDescription)"
            print("🔄 [ORACLE OIDC REFRESH] ❌ Refresh error: \(error)")
            print("🔄 [ORACLE OIDC REFRESH] Error details: \(error.localizedDescription)")
            isRefreshing = false
            return false
        }
    }
    
    // MARK: - Database Operations
    
    /// Load tokens from database for the current authenticated user
    func loadTokens(for userId: String? = nil) async {
        print("📥 [SUPABASE] Loading tokens from database...")
        
        guard let userId = userId else {
            print("📥 [SUPABASE] ❌ No user ID provided - cannot load tokens securely")
            print("📥 [SUPABASE] ⚠️ Attempting to get current user from Supabase session...")
            
            // Fallback: try to get current user from session
            do {
                let session = try await supabase.auth.session
                let currentUserId = session.user.id.uuidString
                print("📥 [SUPABASE] ✅ Found current user from session: \(currentUserId)")
                await loadTokens(for: currentUserId)
                return
            } catch {
                print("📥 [SUPABASE] ❌ Could not get current user from session: \(error)")
                return
            }
        }
        
        print("📥 [SUPABASE] Filtering tokens for user: \(userId)")
        
        do {
            let response: [BIAPIToken] = try await supabase
                .from("biapi_tokens")
                .select()
                .eq("user_id", value: userId)
                .order("created_at", ascending: false)
                .execute()
                .value
            
            // Group tokens by configuration, keeping only the most recent valid token
            let uniqueTokens = Dictionary(grouping: response, by: { $0.configurationId })
                .values
                .compactMap { $0.first { $0.isValid } ?? $0.first }
            
            print("📥 [SUPABASE] ✅ Loaded \(uniqueTokens.count) unique tokens for user \(userId)")
            self.tokens = uniqueTokens
            
            // Update current token to match the active configuration if available
            self.currentToken = uniqueTokens.first { $0.isValid }
            
        } catch {
            print("📥 [SUPABASE] ❌ Error loading BIAPI tokens: \(error)")
            print("📥 [SUPABASE] Error details: \(error.localizedDescription)")
        }
    }
    
    /// Load tokens for a specific configuration and user
    func loadTokensForConfiguration(_ configurationId: UUID, for userId: String? = nil) async {
        print("📥 [SUPABASE] Loading tokens for configuration: \(configurationId)")
        
        guard let userId = userId else {
            print("📥 [SUPABASE] ❌ No user ID provided - cannot load tokens securely")
            return
        }
        
        print("📥 [SUPABASE] Filtering tokens for user: \(userId)")
        
        do {
            let response: [BIAPIToken] = try await supabase
                .from("biapi_tokens")
                .select()
                .eq("configuration_id", value: configurationId)
                .eq("user_id", value: userId)
                .order("created_at", ascending: false)
                .execute()
                .value
            
            // Update tokens array - remove old tokens for this configuration and add new ones
            tokens.removeAll { $0.configurationId == configurationId }
            if let latestToken = response.first {
                tokens.append(latestToken)
                // Update current token if this is for the active configuration
                if latestToken.isValid {
                    currentToken = latestToken
                }
            }
            
            print("📥 [SUPABASE] ✅ Loaded \(response.count) tokens for configuration and user")
            
        } catch {
            print("📥 [SUPABASE] ❌ Error loading tokens for configuration: \(error)")
            print("📥 [SUPABASE] Error details: \(error.localizedDescription)")
        }
    }
    
    /// Save a token to database
    func saveToken(_ token: BIAPIToken) async -> Bool {
        print("💾 [SUPABASE] Attempting to save token to database...")
        print("💾 [SUPABASE] Token ID: \(token.id)")
        print("💾 [SUPABASE] Configuration ID: \(token.configurationId)")
        print("💾 [SUPABASE] Access Token: \(token.accessToken.prefix(20))...")
        print("💾 [SUPABASE] Refresh Token: \(token.refreshToken?.prefix(20) ?? "nil")...")
        print("💾 [SUPABASE] Expires At: \(String(describing: token.expiresAt))")
        
        do {
            print("💾 [SUPABASE] Deleting existing tokens for this configuration...")
            // First, delete any existing tokens for this configuration
            try await supabase
                .from("biapi_tokens")
                .delete()
                .eq("configuration_id", value: token.configurationId)
                .execute()
            
            print("💾 [SUPABASE] Executing insert query...")
            let result = try await supabase
                .from("biapi_tokens")
                .insert(token)
                .execute()
            
            print("💾 [SUPABASE] ✅ Insert successful!")
            print("💾 [SUPABASE] Result: \(result)")
            
            // Reload tokens to get the updated list - filter by user for security
            if let userId = token.userId {
                await loadTokens(for: userId)
            }
            return true
            
        } catch {
            errorMessage = "Failed to save token: \(error.localizedDescription)"
            print("💾 [SUPABASE] ❌ Error saving BIAPI token: \(error)")
            print("💾 [SUPABASE] Error details: \(error.localizedDescription)")
            return false
        }
    }
    
    /// Update token last used timestamp
    func updateTokenLastUsed(_ token: BIAPIToken) async {
        do {
            try await supabase
                .from("biapi_tokens")
                .update(["last_used": Date(), "updated_at": Date()])
                .eq("id", value: token.id)
                .execute()
            
            // Update local token
            if let index = tokens.firstIndex(where: { $0.id == token.id }) {
                tokens[index] = BIAPIToken(
                    configurationId: token.configurationId,
                    accessToken: token.accessToken,
                    refreshToken: token.refreshToken,
                    expiresAt: token.expiresAt,
                    brandCode: token.brandCode, // Keep existing brand_code
                    userId: token.userId // Keep existing user_id
                )
            }
            
        } catch {
            print("Error updating token last used: \(error)")
        }
    }
    
    /// Delete a token
    func deleteToken(_ token: BIAPIToken) async -> Bool {
        isLoading = true
        errorMessage = nil
        
        do {
            try await supabase
                .from("biapi_tokens")
                .delete()
                .eq("id", value: token.id)
                .execute()
            
            // Remove from local array
            tokens.removeAll { $0.id == token.id }
            
            // Clear current token if it was deleted
            if currentToken?.id == token.id {
                currentToken = tokens.first { $0.isValid } ?? tokens.first
            }
            
            isLoading = false
            return true
            
        } catch {
            errorMessage = "Failed to delete token: \(error.localizedDescription)"
            print("Error deleting BIAPI token: \(error)")
            isLoading = false
            return false
        }
    }
    
    /// Authenticate using saved credentials if available - smart logic for refresh vs full auth
    func authenticateWithSavedCredentials(for configuration: BIAPIConfiguration) async -> Bool {
        guard let username = configuration.oracleUsername,
              let password = configuration.oraclePassword,
              !username.isEmpty,
              !password.isEmpty else {
            errorMessage = "No saved credentials available for automatic authentication"
            print("🔐 [AUTO AUTH] No saved credentials for configuration: \(configuration.configurationName)")
            return false
        }
        
        print("🔐 [AUTO AUTH] Starting smart authentication for: \(configuration.configurationName)")
        print("🔐 [AUTO AUTH] Username: \(username)")
        
        // Check if we have an existing token for this configuration
        if let existingToken = tokens.first(where: { $0.configurationId == configuration.id }) {
            print("🔐 [AUTO AUTH] Found existing token, checking expiration...")
            print("🔐 [AUTO AUTH] Token expires at: \(existingToken.expiresAt?.description ?? "never")")
            print("🔐 [AUTO AUTH] Token is expired: \(existingToken.isExpired)")
            print("🔐 [AUTO AUTH] Token is valid: \(existingToken.isValid)")
            
            if existingToken.refreshToken != nil {
                // Token has refresh token, try to refresh it (even if expired)
                if existingToken.isExpired {
                    print("🔐 [AUTO AUTH] 🔄 Token is expired - attempting refresh...")
                } else {
                    print("🔐 [AUTO AUTH] 🔄 Token not expired - attempting refresh...")
                }
                let refreshSuccess = await refreshAuthToken(existingToken, configuration: configuration)
                
                if refreshSuccess {
                    print("🔐 [AUTO AUTH] ✅ Token refresh successful")
                    return true
                } else {
                    print("🔐 [AUTO AUTH] ❌ Token refresh failed - falling back to full authentication")
                }
            } else {
                print("🔐 [AUTO AUTH] 🆕 Token expired or no refresh token - doing full authentication...")
            }
        } else {
            print("🔐 [AUTO AUTH] 🆕 No existing token found - doing full authentication...")
        }
        
        // Either no token exists, token is expired, or refresh failed - do full authentication
        return await authenticateAndCreateToken(
            for: configuration, 
            username: username, 
            password: password
        )
    }
    
    // MARK: - Private Methods
    
    private let configurationService = BIAPIConfigurationService()
    
    /// Get configuration for a token
    private func getConfigurationForToken(_ token: BIAPIToken) -> BIAPIConfiguration? {
        return configurationService.configurations.first { $0.id == token.configurationId }
    }
    
    /// Update current token based on active configuration
    func updateCurrentTokenForActiveConfiguration(_ activeConfigurationId: UUID) {
        print("📥 [SUPABASE] Looking for token for configuration: \(activeConfigurationId)")
        print("📥 [SUPABASE] Available tokens: \(tokens.count)")
        for (index, token) in tokens.enumerated() {
            print("📥 [SUPABASE] Token \(index): configId=\(token.configurationId), valid=\(token.isValid)")
        }
        
        let validToken = tokens.first { 
            $0.configurationId == activeConfigurationId && $0.isValid 
        }
        let anyToken = tokens.first { 
            $0.configurationId == activeConfigurationId 
        }
        
        currentToken = validToken ?? anyToken
        
        print("📥 [SUPABASE] Updated current token for active configuration: \(activeConfigurationId)")
        print("📥 [SUPABASE] Found valid token: \(validToken != nil)")
        print("📥 [SUPABASE] Found any token: \(anyToken != nil)")
        print("📥 [SUPABASE] Current token valid: \(currentToken?.isValid ?? false)")
        
        if let token = currentToken {
            print("📥 [SUPABASE] Current token configId: \(token.configurationId)")
        } else {
            print("📥 [SUPABASE] ⚠️ No token found for configuration!")
        }
    }
    
    // MARK: - Cleanup Methods
    
    /// Clear all tokens and reset the service state (for logout)
    func clearAllTokens() {
        print("🧹 [TOKEN_SERVICE] Clearing all tokens and resetting service state")
        tokens.removeAll()
        currentToken = nil
        isLoading = false
        isRefreshing = false
        errorMessage = nil
        print("🧹 [TOKEN_SERVICE] ✅ Service state cleared successfully")
    }
}

// MARK: - Oracle Token Response Model

struct OracleTokenResponse: Codable {
    let accessToken: String
    let tokenType: String
    let expiresIn: Int
    let refreshToken: String?
    let idToken: String?
    
    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case tokenType = "token_type"
        case expiresIn = "expires_in"
        case refreshToken = "refresh_token"
        case idToken = "id_token"
    }
}

// MARK: - Authentication Errors

enum AuthenticationError: Error, LocalizedError {
    case invalidURL
    case invalidResponse
    case tokenRequestFailed(Int)
    case refreshFailed(Int)
    
    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid URL"
        case .invalidResponse:
            return "Invalid response from server"
        case .tokenRequestFailed(let code):
            return "Token request failed with status code: \(code)"
        case .refreshFailed(let code):
            return "Token refresh failed with status code: \(code)"
        }
    }
}