import SwiftUI
import Supabase

struct BIAPIManagementView: View {
    let authManager: AuthManager
    let supabase: SupabaseClient
    @ObservedObject var configurationService: BIAPIConfigurationService
    @ObservedObject var userProfileService: UserProfileService
    let orderTypeService: OrderTypeService
    let orderTypeMappingService: OrderTypeMappingService
    
    @StateObject private var tokenService = BIAPITokenService()
    @StateObject private var locationService = LocationService()
    
    @State private var showingAddConfiguration = false
    @State private var showingOnboarding = false
    @State private var showingTokenAuthentication = false
    @State private var selectedConfiguration: BIAPIConfiguration?
    @State private var showingDeleteAlert = false
    @State private var configurationToDelete: BIAPIConfiguration?
    @State private var hasLoadedInitialData = false
    @State private var viewHasAppeared = false
    @State private var connectionTestResult: String?
    @State private var showingConnectionTestAlert = false
    
    // MARK: - Computed Properties
    
    /// Verifica se l'utente può aggiungere nuove configurazioni
    /// Solo gli admin possono aggiungere configurazioni
    private var canAddConfiguration: Bool {
        return userProfileService.isAdmin
    }
    
    /// Verifica se l'utente può eliminare configurazioni
    /// Solo gli admin possono eliminare configurazioni
    private var canDeleteConfiguration: Bool {
        return userProfileService.isAdmin
    }
    
    // MARK: - Computed Views
    
    @ViewBuilder
    private var activeConfigurationHeader: some View {
        if let activeConfig = configurationService.activeConfiguration {
            ActiveConfigurationHeaderView(
                configuration: activeConfig,
                token: tokenService.currentToken,
                onRefreshToken: {
                    await refreshCurrentToken()
                },
                onTestConnection: {
                    await testCurrentConnection()
                }
            )
            .padding()
            .background(Color(.systemBackground))
            .overlay(
                Rectangle()
                    .frame(height: 1)
                    .foregroundColor(Color(.separator)),
                alignment: .bottom
            )
        }
    }
    
    @ViewBuilder
    private var configurationsList: some View {
        List {
            if configurationService.configurations.isEmpty && !configurationService.isLoading {
                EmptyStateView(
                    onAddConfiguration: {
                        showingAddConfiguration = true
                    },
                    onStartOnboarding: {
                        showingOnboarding = true
                    },
                    canAddConfiguration: canAddConfiguration
                )
            } else {
                ForEach(configurationService.configurations) { configuration in
                    ConfigurationRowView(
                        configuration: configuration,
                        isActive: configuration.id == configurationService.activeConfiguration?.id,
                        token: tokenService.tokens.first { $0.configurationId == configuration.id },
                        canDelete: canDeleteConfiguration,
                        onTap: {
                            selectedConfiguration = configuration
                        },
                        onActivate: {
                            await activateConfiguration(configuration)
                        },
                        onDelete: {
                            configurationToDelete = configuration
                            showingDeleteAlert = true
                        }
                    )
                }
            }
        }
        .listStyle(PlainListStyle())
        .refreshable {
            await refreshData()
        }
    }
    
    @ViewBuilder
    private var userRoleBadge: some View {
        if let profile = userProfileService.currentProfile {
            HStack(spacing: 4) {
                Image(systemName: profile.roleSystemImage)
                    .font(.caption)
                    .foregroundColor(.orange)
                Text(profile.roleStatus.rawValue)
                    .font(.caption)
                    .fontWeight(.medium)
                    .foregroundColor(.orange)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.orange.opacity(0.1))
            .cornerRadius(8)
        }
    }
    
    @ViewBuilder
    private var loadingOverlay: some View {
        if !hasLoadedInitialData || (configurationService.isLoading && configurationService.configurations.isEmpty) {
            ProgressView("Loading configurations...")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(.systemBackground))
        }
    }
    
    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                activeConfigurationHeader
                configurationsList
            }
            .navigationTitle("BIAPI Management")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 16) {
                        // Onboarding button
                        Button(action: {
                            showingOnboarding = true
                        }) {
                            Image(systemName: "hand.raised.fill")
                                .foregroundColor(.cyan)
                        }
                        .disabled(!canAddConfiguration)
                        
                        // Add configuration button
                        Button(action: {
                            showingAddConfiguration = true
                        }) {
                            Image(systemName: "plus")
                        }
                        .disabled(!canAddConfiguration)
                    }
                }
            }
            .overlay {
                loadingOverlay
            }
        }
        .task {
            await refreshData()
            await loadUserProfileSafely()
            hasLoadedInitialData = true
        }
        .onAppear {
            // Fallback per assicurarsi che i dati vengano caricati
            if !hasLoadedInitialData || !viewHasAppeared {
                Task {
                    await refreshData()
                    hasLoadedInitialData = true
                    viewHasAppeared = true
                }
            } else if viewHasAppeared {
                // Refresh solo se necessario quando la vista riappare
                Task {
                    await refreshData()
                    await loadUserProfileSafely()
                }
            }
        }
        .sheet(isPresented: $showingOnboarding) {
            OnboardingView(
                configurationService: configurationService,
                authManager: authManager,
                onDismiss: nil // Use default dismiss behavior for sheet
            )
        }
        .sheet(isPresented: $showingAddConfiguration) {
            NavigationStack {
                TokenConfigurationView(
                    configuration: nil,
                    configurationService: configurationService,
                    authManager: authManager,
                    userProfileService: userProfileService
                )
            }
        }
        .sheet(item: $selectedConfiguration) { config in
            NavigationStack {
                TokenConfigurationDetailView(
                    configuration: config,
                    configurationService: configurationService,
                    tokenService: tokenService,
                    authManager: authManager,
                    userProfileService: userProfileService,
                    orderTypeService: orderTypeService,
                    orderTypeMappingService: orderTypeMappingService,
                    locationService: locationService
                )
            }
            .onAppear {
                // Assicuriamoci che i dati siano aggiornati quando il sheet si apre
                Task {
                    await tokenService.loadTokens(for: authManager.currentUser?.id.uuidString)
                }
            }
        }
        .alert("Delete Configuration", isPresented: $showingDeleteAlert) {
            Button("Cancel", role: .cancel) { }
            Button("Delete", role: .destructive) {
                if let config = configurationToDelete {
                    Task {
                        await deleteConfiguration(config)
                    }
                }
            }
        } message: {
            Text("Are you sure you want to delete this configuration? This action cannot be undone.")
        }
        .alert("Error", isPresented: .constant(configurationService.errorMessage != nil || tokenService.errorMessage != nil || userProfileService.errorMessage != nil)) {
            Button("OK") {
                configurationService.errorMessage = nil
                tokenService.errorMessage = nil
                userProfileService.errorMessage = nil
            }
        } message: {
            Text(configurationService.errorMessage ?? tokenService.errorMessage ?? userProfileService.errorMessage ?? "")
        }
        .alert("Connection Test", isPresented: $showingConnectionTestAlert) {
            Button("OK") {
                connectionTestResult = nil
            }
        } message: {
            Text(connectionTestResult ?? "")
        }
    }
    
    // MARK: - Actions
    
    private func loadUserProfileSafely() async {
        await userProfileService.loadCurrentUserProfile()
        
        // If session is missing, try to handle it gracefully
        if let errorMessage = userProfileService.errorMessage,
           errorMessage.contains("Auth session missing") {
            print("⚠️ [BIAPI] Auth session missing, might need re-authentication")
            // The error will be shown to the user via the alert
        }
    }
    
    private func refreshData() async {
        let userId = authManager.currentUser?.id.uuidString
        await configurationService.loadConfigurations(userId: userId)
        
        // Always load tokens if there are configurations
        if !configurationService.configurations.isEmpty {
            await tokenService.loadTokens(for: authManager.currentUser?.id.uuidString)
            
            // If there's an active configuration, ensure its token is loaded and current
            if let activeConfig = configurationService.activeConfiguration {
                await tokenService.loadTokensForConfiguration(activeConfig.id, for: authManager.currentUser?.id.uuidString)
                tokenService.updateCurrentTokenForActiveConfiguration(activeConfig.id)
            }
        }
        
        // UI updates will happen automatically via @Published
    }
    
    private func activateConfiguration(_ configuration: BIAPIConfiguration) async {
        print("🎯 [UI] Activating configuration: \(configuration.configurationName)")
        let success = await configurationService.setActiveConfiguration(configuration)
        print("🎯 [UI] Activation result: \(success)")
        
        if success {
            print("🎯 [UI] Loading tokens for newly active configuration...")
            // Load tokens specifically for this configuration to ensure they're current
            await tokenService.loadTokensForConfiguration(configuration.id, for: authManager.currentUser?.id.uuidString)
            // Update current token to match the newly active configuration
            tokenService.updateCurrentTokenForActiveConfiguration(configuration.id)
            // Also reload all tokens to ensure the list is complete
            await tokenService.loadTokens(for: authManager.currentUser?.id.uuidString)
            
            // Force refresh the configurations to ensure UI is updated
            print("🎯 [UI] Refreshing configuration list...")
            let userId = authManager.currentUser?.id.uuidString
            await configurationService.loadConfigurations(userId: userId)
            
            print("🎯 [UI] ✅ Configuration activation complete")
        } else {
            print("🎯 [UI] ❌ Configuration activation failed")
        }
    }
    
    private func deleteConfiguration(_ configuration: BIAPIConfiguration) async {
        // Clear tokens first
        // Clear tokens for this configuration
        tokenService.tokens.removeAll { $0.configurationId == configuration.id }
        if tokenService.currentToken?.configurationId == configuration.id {
            tokenService.currentToken = nil
        }
        
        // Then delete configuration
        let success = await configurationService.deleteConfiguration(configuration)
        if success {
            // If this was the active configuration, clear current token
            if configurationService.activeConfiguration?.id == configuration.id {
                tokenService.currentToken = nil
            }
        }
    }
    
    private func refreshCurrentToken() async {
        guard let currentToken = tokenService.currentToken else { return }
        guard let activeConfig = configurationService.activeConfiguration else { return }
        _ = await tokenService.refreshAuthToken(currentToken, configuration: activeConfig)
    }
    
    private func testCurrentConnection() async {
        guard let activeConfig = configurationService.activeConfiguration else { 
            print("Connection test: No active configuration")
            return 
        }
        
        // Find token for the active configuration
        guard let token = tokenService.tokens.first(where: { 
            $0.configurationId == activeConfig.id && $0.isValid 
        }) else {
            print("Connection test: No valid token for active configuration")
            return
        }
        
        print("🔗 [CONNECTION_TEST] Testing connectivity for: \(activeConfig.configurationName)")
        print("🔗 [CONNECTION_TEST] Using endpoint: getLocationDimensions")
        
        do {
            let result = try await performConnectivityTest(
                configuration: activeConfig,
                token: token
            )
            
            print("🔗 [CONNECTION_TEST] ✅ Test successful: \(result.message)")
            
            // Show result to user
            await MainActor.run {
                connectionTestResult = result.success ? "✅ \(result.message)" : "❌ \(result.message)"
                showingConnectionTestAlert = true
            }
            
        } catch {
            print("🔗 [CONNECTION_TEST] ❌ Test failed: \(error.localizedDescription)")
            
            // Show error to user
            await MainActor.run {
                connectionTestResult = "❌ Connection failed: \(error.localizedDescription)"
                showingConnectionTestAlert = true
            }
        }
    }
    
    private func performConnectivityTest(
        configuration: BIAPIConfiguration,
        token: BIAPIToken
    ) async throws -> (success: Bool, message: String) {
        
        let urlString = "\(configuration.baseURL)/bi/v1/\(configuration.orgIdentifier)/getLocationDimensions"
        
        guard let url = URL(string: urlString) else {
            throw URLError(.badURL)
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token.accessToken)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 30.0 // Shorter timeout for connectivity test
        
        // Simple request body - get all locations to test connectivity
        let requestBody: [String: Any] = [:]
        let jsonData = try JSONSerialization.data(withJSONObject: requestBody, options: [])
        request.httpBody = jsonData
        
        let (_, response) = try await URLSession.shared.data(for: request)
        
        if let httpResponse = response as? HTTPURLResponse {
            switch httpResponse.statusCode {
            case 200:
                return (true, "Connection successful")
            case 401:
                return (false, "Authentication failed - token may be expired")
            case 403:
                return (false, "Access denied - check organization permissions")
            case 404:
                return (false, "Endpoint not found - check configuration")
            case 500...599:
                return (false, "Server error (\(httpResponse.statusCode))")
            default:
                return (false, "HTTP \(httpResponse.statusCode)")
            }
        }
        
        return (false, "Invalid response")
    }
}

// MARK: - Supporting Views

struct ActiveConfigurationHeaderView: View {
    let configuration: BIAPIConfiguration
    let token: BIAPIToken?
    let onRefreshToken: () async -> Void
    let onTestConnection: () async -> Void
    
    @State private var isRefreshing = false
    @State private var isTesting = false
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Active Configuration")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                                            HStack(spacing: 8) {
                            Text(configuration.configurationName)
                                .font(.headline)
                                .fontWeight(.semibold)
                        }
                }
                
                Spacer()
                
                TokenStatusBadge(token: token)
            }
            
            if let token = token {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Token Status")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        
                        Text(token.formattedTimeUntilExpiry)
                            .font(.caption)
                            .fontWeight(.medium)
                    }
                    
                    Spacer()
                    
                    HStack(spacing: 8) {
                        Button(action: {
                            Task {
                                isTesting = true
                                await onTestConnection()
                                isTesting = false
                            }
                        }) {
                            HStack(spacing: 4) {
                                if isTesting {
                                    ProgressView()
                                        .scaleEffect(0.8)
                                } else {
                                    Image(systemName: "antenna.radiowaves.left.and.right")
                                        .font(.caption)
                                }
                                Text("Test")
                                    .font(.caption)
                                    .fontWeight(.medium)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.blue.opacity(0.1))
                            .foregroundColor(.blue)
                            .cornerRadius(8)
                        }
                        .disabled(isTesting)
                        
                        if token.expiresSoon {
                            Button(action: {
                                Task {
                                    isRefreshing = true
                                    await onRefreshToken()
                                    isRefreshing = false
                                }
                            }) {
                                HStack(spacing: 4) {
                                    if isRefreshing {
                                        ProgressView()
                                            .scaleEffect(0.8)
                                    } else {
                                        Image(systemName: "arrow.clockwise")
                                            .font(.caption)
                                    }
                                    Text("Refresh")
                                        .font(.caption)
                                        .fontWeight(.medium)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.orange.opacity(0.1))
                                .foregroundColor(.orange)
                                .cornerRadius(8)
                            }
                            .disabled(isRefreshing)
                        }
                    }
                }
            }
        }
    }
}

struct ConfigurationRowView: View {
    let configuration: BIAPIConfiguration
    let isActive: Bool
    let token: BIAPIToken?
    let canDelete: Bool
    let onTap: () -> Void
    let onActivate: () async -> Void
    let onDelete: () -> Void
    
    @State private var isActivating = false
    
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(configuration.configurationName)
                        .font(.headline)
                        .fontWeight(.medium)
                    
                    if isActive {
                        Text("ACTIVE")
                            .font(.caption2)
                            .fontWeight(.bold)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.green)
                            .foregroundColor(.white)
                            .cornerRadius(4)
                    }
                    

                }
                
                Text(configuration.baseURL)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                
                Text("Org: \(configuration.orgIdentifier)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            VStack(alignment: .trailing, spacing: 4) {
                TokenStatusBadge(token: token)
                
                if !isActive {
                    Button(action: {
                        Task {
                            isActivating = true
                            await onActivate()
                            isActivating = false
                        }
                    }) {
                        Group {
                            if isActivating {
                                ProgressView()
                                    .scaleEffect(0.8)
                            } else {
                                Text("Activate")
                                    .font(.caption)
                                    .fontWeight(.medium)
                            }
                        }
                        .frame(width: 60, height: 24)
                        .background(Color.blue.opacity(0.1))
                        .foregroundColor(.blue)
                        .cornerRadius(6)
                    }
                    .disabled(isActivating)
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            onTap()
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if canDelete {
                Button(role: .destructive, action: onDelete) {
                    Label("Delete", systemImage: "trash")
                }
            }
        }
        .contextMenu {
            Button(action: onTap) {
                Label("Edit Configuration", systemImage: "pencil")
            }
            
            if !isActive {
                Button(action: {
                    Task { await onActivate() }
                }) {
                    Label("Set as Active", systemImage: "checkmark.circle")
                }
            }
            
            if canDelete {
                Divider()
                
                Button(role: .destructive, action: onDelete) {
                    Label("Delete Configuration", systemImage: "trash")
                }
            }
        }
    }
}

struct TokenStatusBadge: View {
    let token: BIAPIToken?
    
    var body: some View {
        Group {
            if let token = token {
                HStack(spacing: 4) {
                    Image(systemName: token.status.systemImage)
                        .font(.caption2)
                    
                    Text(token.status.rawValue)
                        .font(.caption2)
                        .fontWeight(.medium)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(colorForStatus(token.status).opacity(0.15))
                .foregroundColor(colorForStatus(token.status))
                .cornerRadius(8)
            } else {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.caption2)
                    
                    Text("No Token")
                        .font(.caption2)
                        .fontWeight(.medium)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.gray.opacity(0.15))
                .foregroundColor(.gray)
                .cornerRadius(8)
            }
        }
    }
    
    private func colorForStatus(_ status: TokenStatus) -> Color {
        switch status {
        case .valid:
            return .green
        case .expiring:
            return .orange
        case .expired:
            return .red
        }
    }
}

struct EmptyStateView: View {
    let onAddConfiguration: () -> Void
    let onStartOnboarding: () -> Void
    let canAddConfiguration: Bool
    
    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: canAddConfiguration ? "server.rack" : "lock.shield")
                .font(.system(size: 60))
                .foregroundColor(canAddConfiguration ? .gray : .orange)
            
            VStack(spacing: 8) {
                Text("No BIAPI Configurations")
                    .font(.title2)
                    .fontWeight(.semibold)
                
                if canAddConfiguration {
                    Text("Add your first Oracle BI API configuration to get started")
                        .font(.body)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                } else {
                    Text("You need admin privileges to add configurations")
                        .font(.body)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            
            if canAddConfiguration {
                VStack(spacing: 16) {
                    // Primary onboarding button
                    Button(action: onStartOnboarding) {
                        HStack(spacing: 8) {
                            Image(systemName: "hand.raised.fill")
                                .font(.headline)
                            Text("Get Started with Setup Guide")
                                .font(.headline)
                                .fontWeight(.semibold)
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(
                            LinearGradient(
                                colors: [Color.cyan, Color.blue],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .cornerRadius(12)
                    }
                    
                    Text("or")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    // Secondary manual button
                    Button(action: onAddConfiguration) {
                        Text("Add Configuration Manually")
                            .font(.subheadline)
                            .foregroundColor(.blue)
                    }
                }
                .padding(.horizontal, 40)
            } else {
                Button(action: onAddConfiguration) {
                    Text("Add Configuration")
                        .font(.headline)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.gray)
                        .cornerRadius(12)
                }
                .disabled(true)
                .padding(.horizontal, 40)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }
}

