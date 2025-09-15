import SwiftUI
import Supabase

struct TokenConfigurationDetailView: View {
    let configuration: BIAPIConfiguration
    let configurationService: BIAPIConfigurationService
    let tokenService: BIAPITokenService
    let authManager: AuthManager
    let userProfileService: UserProfileService
    let orderTypeService: OrderTypeService
    let orderTypeMappingService: OrderTypeMappingService
    let locationService: LocationService
    
    @Environment(\.dismiss) private var dismiss
    
    @State private var showingEditConfiguration = false
    @State private var showingDeleteAlert = false
    @State private var showingAPITester = false
    @State private var showingOrderTypeMapping = false
    @State private var isLoading = true
    @State private var currentConfiguration: BIAPIConfiguration
    
    init(configuration: BIAPIConfiguration, configurationService: BIAPIConfigurationService, tokenService: BIAPITokenService, authManager: AuthManager, userProfileService: UserProfileService, orderTypeService: OrderTypeService, orderTypeMappingService: OrderTypeMappingService, locationService: LocationService) {
        self.configuration = configuration
        self.configurationService = configurationService
        self.tokenService = tokenService
        self.authManager = authManager
        self.userProfileService = userProfileService
        self.orderTypeService = orderTypeService
        self.orderTypeMappingService = orderTypeMappingService
        self.locationService = locationService
        self._currentConfiguration = State(initialValue: configuration)
    }
    
    var configurationTokens: [BIAPIToken] {
        tokenService.tokens.filter { $0.configurationId == configuration.id }
    }
    
    /// Verifica se l'utente può eliminare configurazioni
    /// Solo gli admin possono eliminare configurazioni
    private var canDeleteConfiguration: Bool {
        return userProfileService.isAdmin
    }
    
    var body: some View {
        Group {
            if isLoading {
                ProgressView("Loading configuration details...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.systemBackground))
            } else {
                mainContent
            }
        }
        .navigationTitle(currentConfiguration.configurationName)
        .navigationBarTitleDisplayMode(.large)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button("Done") {
                    dismiss()
                }
                .fontWeight(.semibold)
            }
        }
        .task {
            await loadData()
        }
        .sheet(isPresented: $showingEditConfiguration) {
            NavigationStack {
                TokenConfigurationView(
                    configuration: configuration,
                    configurationService: configurationService,
                    authManager: authManager,
                    userProfileService: userProfileService
                )
            }
        }

        .sheet(isPresented: $showingAPITester) {
            NavigationStack {
                APITesterView(
                    configuration: configuration,
                    tokenService: tokenService
                )
            }
        }
        .sheet(isPresented: $showingOrderTypeMapping) {
            OrderTypeMappingView(
                configuration: configuration,
                orderTypeService: orderTypeService,
                mappingService: orderTypeMappingService,
                authManager: authManager
            )
        }
        .alert("Delete Configuration", isPresented: $showingDeleteAlert) {
            Button("Cancel", role: .cancel) { }
            Button("Delete", role: .destructive) {
                Task {
                    await deleteConfiguration()
                }
            }
        } message: {
            Text("Are you sure you want to delete this configuration and all its tokens? This action cannot be undone.")
        }
        .alert("Error", isPresented: .constant(configurationService.errorMessage != nil || tokenService.errorMessage != nil || orderTypeService.errorMessage != nil || locationService.errorMessage != nil)) {
            Button("OK") {
                configurationService.errorMessage = nil
                tokenService.errorMessage = nil
                orderTypeService.clearError()
                locationService.clearError()
            }
        } message: {
            Text(configurationService.errorMessage ?? tokenService.errorMessage ?? orderTypeService.errorMessage ?? locationService.errorMessage ?? "")
        }
    }
    
    private var mainContent: some View {
        List {
            // Configuration Info Section
            Section {
                ConfigurationInfoView(configuration: currentConfiguration)
            } header: {
                Text("Configuration Details")
            }
            
            // Token Management Section
            Section {
                TokenManagementView(
                    tokens: configurationTokens,
                    currentToken: tokenService.currentToken,
                    isRefreshing: tokenService.isRefreshing,
                    configuration: configuration,
                    onAutoAuthenticate: {
                        _ = await tokenService.authenticateWithSavedCredentials(for: configuration)
                    },
                    onRefresh: { token in
                        _ = await tokenService.refreshAuthToken(token, configuration: configuration)
                    },
                    onDelete: { token in
                        _ = await tokenService.deleteToken(token)
                    },
                    onSetCurrent: { token in
                        tokenService.currentToken = token
                    }
                )
            } header: {
                Text("Token Management")
            } footer: {
                Text("Tokens are used to authenticate API requests. Keep them secure and refresh them before they expire.")
            }
            
            // Order Types Section
            Section {
                OrderTypesView(
                    configuration: configuration,
                    orderTypeService: orderTypeService,
                    tokenService: tokenService,
                    onDataRefresh: {
                        await loadData()
                    }
                )
                
                // Order Type Mapping Button
                Button(action: {
                    showingOrderTypeMapping = true
                }) {
                    HStack {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .foregroundColor(.green)
                        
                        Text("Order Type Mapping")
                            .fontWeight(.medium)
                        
                        Spacer()
                        
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 8)
                }
                .buttonStyle(.bordered)
                .tint(.green)
            } header: {
                Text("Order Types")
            } footer: {
                Text("Order types define the different types of orders (e.g., Eat In, Take Out). Generate them using the default location reference.")
            }
            
            // API Configuration Section
            Section {
                Toggle("Use Quarter Hour API", isOn: Binding(
                    get: { currentConfiguration.useQuarterHourForSales },
                    set: { newValue in
                        Task {
                            await updateQuarterHourSetting(newValue)
                        }
                    }
                ))
            } header: {
                Text("API Configuration")
            } footer: {
                Text("Enable Quarter Hour API (getOrderTypeQuarterHourTotals) instead of the default Guest Check API (getGuestCheck) for sales data. Quarter Hour API provides more detailed timing information.")
            }
            
            // Locations Section
            Section {
                Text("Locations are managed automatically by the system")
                    .foregroundColor(.secondary)
                    .font(.body)
            } header: {
                Text("Locations")
            } footer: {
                Text("Locations represent the different stores or venues in your organization. Generate them to get the complete list from the API.")
            }
            
            // API Testing Section
            if tokenService.currentToken?.isValid == true {
                Section {
                    Button(action: {
                        showingAPITester = true
                    }) {
                        HStack {
                            Image(systemName: "testtube.2")
                                .foregroundColor(.blue)
                            
                            Text("Test API Endpoints")
                                .foregroundColor(.primary)
                            
                            Spacer()
                            
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                } header: {
                    Text("API Testing")
                } footer: {
                    Text("Test various BIAPI endpoints to verify connectivity and token validity.")
                }
            }
            
            // Configuration Actions Section
            Section {
                // Edit Configuration
                Button(action: {
                    showingEditConfiguration = true
                }) {
                    HStack {
                        Image(systemName: "pencil")
                            .foregroundColor(.blue)
                        
                        Text("Edit Configuration")
                            .foregroundColor(.primary)
                    }
                }
                
                // Set as Active
                if !configuration.isActive {
                    Button(action: {
                        Task {
                            await configurationService.setActiveConfiguration(configuration)
                        }
                    }) {
                        HStack {
                            Image(systemName: "checkmark.circle")
                                .foregroundColor(.green)
                            
                            Text("Set as Active")
                                .foregroundColor(.primary)
                            
                            if configurationService.isLoading {
                                Spacer()
                                ProgressView()
                                    .scaleEffect(0.8)
                            }
                        }
                    }
                    .disabled(configurationService.isLoading)
                }
                
                // Clear All Tokens
                if !configurationTokens.isEmpty {
                    Button(action: {
                        Task {
                            // Clear tokens for this configuration
                            tokenService.tokens.removeAll { $0.configurationId == configuration.id }
                            if tokenService.currentToken?.configurationId == configuration.id {
                                tokenService.currentToken = nil
                            }
                        }
                    }) {
                        HStack {
                            Image(systemName: "clear")
                                .foregroundColor(.orange)
                            
                            Text("Clear All Tokens")
                                .foregroundColor(.primary)
                        }
                    }
                }
                
                // Delete Configuration (only for admins)
                if canDeleteConfiguration {
                    Button(action: {
                        showingDeleteAlert = true
                    }) {
                        HStack {
                            Image(systemName: "trash")
                                .foregroundColor(.red)
                            
                            Text("Delete Configuration")
                                .foregroundColor(.red)
                        }
                    }
                }
            } header: {
                Text("Actions")
            }
        }
    }
    
    // MARK: - Actions
    
    private func loadData() async {
        await tokenService.loadTokens(for: authManager.currentUser?.id.uuidString)
        await orderTypeService.loadOrderTypes(for: configuration.id)
        await locationService.loadLocations(for: configuration.id)
        await MainActor.run {
            isLoading = false
        }
    }
    
    private func deleteConfiguration() async {
        // Clear tokens for this configuration
        tokenService.tokens.removeAll { $0.configurationId == configuration.id }
        if tokenService.currentToken?.configurationId == configuration.id {
            tokenService.currentToken = nil
        }
        let success = await configurationService.deleteConfiguration(configuration)
        
        if success {
            dismiss()
        }
    }
    
    // MARK: - Quarter Hour Configuration
    
    private func updateQuarterHourSetting(_ enabled: Bool) async {
        // Create updated configuration with new Quarter Hour setting
        let updatedConfiguration = BIAPIConfiguration(
            id: currentConfiguration.id,
            configurationName: currentConfiguration.configurationName,
            baseURL: currentConfiguration.baseURL,
            orgIdentifier: currentConfiguration.orgIdentifier,
            authURL: currentConfiguration.authURL,
            clientId: currentConfiguration.clientId,
            clientSecret: currentConfiguration.clientSecret,
            isActive: currentConfiguration.isActive,
            createdAt: currentConfiguration.createdAt,
            userId: currentConfiguration.userId,
            oracleUsername: currentConfiguration.oracleUsername,
            oraclePassword: currentConfiguration.oraclePassword,
            locRefBlacklist: currentConfiguration.locRefBlacklist,
            defaultLocRef: currentConfiguration.defaultLocRef,
            useQuarterHourForSales: enabled
        )
        
        // Update configuration in the service
        let success = await configurationService.updateConfiguration(updatedConfiguration)
        
        if success {
            print("✅ Quarter Hour setting updated to: \(enabled)")
            // Update the current configuration state to reflect the change
            await MainActor.run {
                currentConfiguration = updatedConfiguration
            }
        } else {
            print("❌ Failed to update Quarter Hour setting")
        }
    }
}

// MARK: - Supporting Views

struct ConfigurationInfoView: View {
    let configuration: BIAPIConfiguration
    
    var body: some View {
        VStack(spacing: 12) {
            InfoRow(label: "Name", value: configuration.configurationName)
            InfoRow(label: "Base URL", value: configuration.baseURL)
            InfoRow(label: "Organization ID", value: configuration.orgIdentifier)
            InfoRow(label: "Full API URL", value: configuration.fullAPIBaseURL)
            if let defaultLocRef = configuration.defaultLocRef, !defaultLocRef.isEmpty {
                InfoRow(label: "Default LocRef", value: defaultLocRef)
            }
            
            HStack {
                Text("Status")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                Spacer()
                
                HStack(spacing: 4) {
                    Image(systemName: configuration.isActive ? "checkmark.circle.fill" : "circle")
                        .foregroundColor(configuration.isActive ? .green : .gray)
                        .font(.caption)
                    
                    Text(configuration.isActive ? "Active" : "Inactive")
                        .font(.caption)
                        .fontWeight(.medium)
                        .foregroundColor(configuration.isActive ? .green : .gray)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

struct InfoRow: View {
    let label: String
    let value: String
    
    var body: some View {
        HStack(alignment: .top) {
            Text(label)
                .font(.caption)
                .foregroundColor(.secondary)
                .frame(minWidth: 80, alignment: .leading)
            
            Spacer()
            
            Text(value)
                .font(.caption)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }
}

struct TokenManagementView: View {
    let tokens: [BIAPIToken]
    let currentToken: BIAPIToken?
    let isRefreshing: Bool
    let configuration: BIAPIConfiguration
    let onAutoAuthenticate: () async -> Void
    let onRefresh: (BIAPIToken) async -> Void
    let onDelete: (BIAPIToken) async -> Void
    let onSetCurrent: (BIAPIToken) -> Void
    
    private var hasCredentials: Bool {
        configuration.oracleUsername != nil && 
        configuration.oraclePassword != nil &&
        !configuration.oracleUsername!.isEmpty &&
        !configuration.oraclePassword!.isEmpty
    }
    
    var body: some View {
        VStack(spacing: 12) {
            // Auto Authentication Button (if credentials are saved)
            if hasCredentials {
                Button(action: {
                    Task { await onAutoAuthenticate() }
                }) {
                    HStack {
                        Image(systemName: "key.horizontal.fill")
                            .foregroundColor(.green)
                        
                        Text("Auto-Authenticate")
                            .fontWeight(.medium)
                        
                        
                        
                        Spacer()
                    }
                    .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
            }
            

            
            // Tokens List
            if tokens.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "key.slash")
                        .font(.title2)
                        .foregroundColor(.gray)
                    
                    Text("No tokens available")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    Text("Add a token to start making API calls")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.vertical, 20)
                .frame(maxWidth: .infinity)
            } else {
                ForEach(tokens) { token in
                    TokenRowView(
                        token: token,
                        isCurrent: currentToken?.id == token.id,
                        isRefreshing: isRefreshing && currentToken?.id == token.id,
                        onRefresh: {
                            await onRefresh(token)
                        },
                        onSetCurrent: {
                            onSetCurrent(token)
                        }
                    )
                    .padding(.vertical, 4)
                }
            }
        }
    }
}

struct TokenRowView: View {
    let token: BIAPIToken
    let isCurrent: Bool
    let isRefreshing: Bool
    let onRefresh: () async -> Void
    let onSetCurrent: () -> Void
    
    @State private var showingTokenDetails = false
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text("Token")
                            .font(.caption)
                            .fontWeight(.medium)
                        
                        if isCurrent {
                            Text("CURRENT")
                                .font(.caption2)
                                .fontWeight(.bold)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Color.blue)
                                .foregroundColor(.white)
                                .cornerRadius(3)
                        }
                    }
                    
                    Text("Created: \(token.createdAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                
                Spacer()
                
                TokenStatusBadge(token: token)
            }
            
            HStack {
                Text("Expires: \(token.formattedTimeUntilExpiry)")
                    .font(.caption2)
                    .foregroundColor(token.status == .expired ? .red : .secondary)
                
                Spacer()
                
                HStack(spacing: 8) {
                    if !isCurrent && token.isValid {
                        Button("Use") {
                            onSetCurrent()
                        }
                        .font(.caption2)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.blue.opacity(0.1))
                        .foregroundColor(.blue)
                        .cornerRadius(6)
                    }
                    
                    if token.expiresSoon && token.refreshToken != nil {
                        Button(action: {
                            Task { await onRefresh() }
                        }) {
                            if isRefreshing {
                                ProgressView()
                                    .scaleEffect(0.7)
                            } else {
                                Text("Refresh")
                            }
                        }
                        .font(.caption2)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.orange.opacity(0.1))
                        .foregroundColor(.orange)
                        .cornerRadius(6)
                        .disabled(isRefreshing)
                    }
                    

                }
            }
        }
        .padding(12)
        .background(Color(.systemGray6))
        .cornerRadius(12)
        .contentShape(Rectangle())
        .onTapGesture {
            // Solo se non stiamo cliccando su un pulsante
            showingTokenDetails = true
        }
        .sheet(isPresented: $showingTokenDetails) {
            NavigationStack {
                TokenDetailsView(token: token)
            }
        }

    }
}

// MARK: - Token Details View

struct TokenDetailsView: View {
    let token: BIAPIToken
    
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        List {
            Section {
                TokenInfoRow(label: "Token ID", value: token.id.uuidString)
                TokenInfoRow(label: "Configuration ID", value: token.configurationId.uuidString)
                TokenInfoRow(label: "Brand Code", value: token.brandCode ?? "Not set")
                TokenInfoRow(label: "User ID", value: token.userId ?? "Not set")
            } header: {
                Text("Token Information")
            }
            
            Section {
                TokenInfoRow(label: "Token Type", value: token.tokenType)
                TokenInfoRow(label: "Access Token", value: String(token.accessToken.prefix(20)) + "...")
                if let refreshToken = token.refreshToken {
                    TokenInfoRow(label: "Refresh Token", value: String(refreshToken.prefix(20)) + "...")
                }
            } header: {
                Text("Authentication Details")
            }
            
            Section {
                TokenInfoRow(label: "Created", value: token.createdAt.formatted(date: .complete, time: .complete))
                TokenInfoRow(label: "Updated", value: token.updatedAt.formatted(date: .complete, time: .complete))
                if let lastUsed = token.lastUsed {
                    TokenInfoRow(label: "Last Used", value: lastUsed.formatted(date: .complete, time: .complete))
                }
                if let expiresAt = token.expiresAt {
                    TokenInfoRow(label: "Expires", value: expiresAt.formatted(date: .complete, time: .complete))
                }
            } header: {
                Text("Timestamps")
            }
            
            Section {
                HStack {
                    Text("Status")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    Spacer()
                    
                    TokenStatusBadge(token: token)
                }
                
                HStack {
                    Text("Time Until Expiry")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    Spacer()
                    
                    Text(token.formattedTimeUntilExpiry)
                        .font(.caption)
                        .fontWeight(.medium)
                        .foregroundColor(token.status == .expired ? .red : .secondary)
                }
                
                if token.expiresSoon {
                    HStack {
                        Text("⚠️ Warning")
                            .font(.caption)
                            .foregroundColor(.orange)
                        
                        Spacer()
                        
                        Text("Token expires soon")
                            .font(.caption)
                            .foregroundColor(.orange)
                    }
                }
            } header: {
                Text("Status")
            }
        }
        .navigationTitle("Token Details")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button("Done") {
                    dismiss()
                }
                .fontWeight(.semibold)
            }
        }
    }
}

struct TokenInfoRow: View {
    let label: String
    let value: String
    
    var body: some View {
        HStack(alignment: .top) {
            Text(label)
                .font(.caption)
                .foregroundColor(.secondary)
                .frame(minWidth: 100, alignment: .leading)
            
            Spacer()
            
            Text(value)
                .font(.caption)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }
}

// MARK: - Order Types View

struct OrderTypesView: View {
    let configuration: BIAPIConfiguration
    let orderTypeService: OrderTypeService
    let tokenService: BIAPITokenService
    let onDataRefresh: () async -> Void
    
    @State private var showingOrderTypesList = false
    
    var body: some View {
        VStack(spacing: 12) {
            // Default Location Reference Info
            if let defaultLocRef = configuration.defaultLocRef, !defaultLocRef.isEmpty {
                HStack {
                    Text("Default Location Reference:")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    Spacer()
                    
                    Text(defaultLocRef)
                        .font(.caption)
                        .fontWeight(.medium)
                        .foregroundColor(.primary)
                }
            } else {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.orange)
                        .font(.caption)
                    
                    Text("No default location reference configured")
                        .font(.caption)
                        .foregroundColor(.orange)
                    
                    Spacer()
                }
            }
            
            // Generate Order Types Button
            if let defaultLocRef = configuration.defaultLocRef, !defaultLocRef.isEmpty {
                VStack(spacing: 8) {
                    // Debug info
                    HStack {
                        Text("Token Status:")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        
                        Spacer()
                        
                        if let currentToken = tokenService.currentToken {
                            Text(currentToken.isValid ? "Valid" : "Invalid")
                                .font(.caption2)
                                .foregroundColor(currentToken.isValid ? .green : .red)
                        } else {
                            Text("No Token")
                                .font(.caption2)
                                .foregroundColor(.orange)
                        }
                    }
                    
                    Button(action: {
                        Task {
                            print("🔄 [ORDER TYPES] Button tapped - Starting generation...")
                            print("🔄 [ORDER TYPES] Configuration: \(configuration.configurationName)")
                            print("🔄 [ORDER TYPES] Default LocRef: \(configuration.defaultLocRef ?? "nil")")
                            print("🔄 [ORDER TYPES] Current token valid: \(tokenService.currentToken?.isValid ?? false)")
                            let result = await orderTypeService.generateOrderTypes(for: configuration, tokenService: tokenService)
                            print("🔄 [ORDER TYPES] Generation result: \(result)")
                            
                            // Force refresh of all data after successful generation
                            if result {
                                print("🔄 [ORDER TYPES] Generation successful, refreshing all UI data...")
                                await onDataRefresh()
                                print("✅ [ORDER TYPES] All UI data refreshed")
                            }
                        }
                    }) {
                        HStack {
                            if orderTypeService.isGenerating {
                                ProgressView()
                                    .scaleEffect(0.8)
                            } else {
                                Image(systemName: "arrow.clockwise")
                                    .foregroundColor(.blue)
                            }
                            
                            Text(orderTypeService.isGenerating ? "Generating..." : "Generate Order Types")
                                .fontWeight(.medium)
                            
                            Spacer()
                        }
                        .padding(.vertical, 8)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.blue)
                    .disabled(orderTypeService.isGenerating)
                }
            }
            
            // Order Types Summary
            if orderTypeService.isLoading {
                HStack {
                    ProgressView()
                        .scaleEffect(0.8)
                    Text("Loading order types...")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            } else if orderTypeService.orderTypes.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "list.bullet")
                        .font(.title2)
                        .foregroundColor(.gray)
                    
                    Text("No order types available")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    Text("Generate order types to see the list")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.vertical, 20)
                .frame(maxWidth: .infinity)
            } else {
                // Order Types Summary Card
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text("Order Types")
                                    .font(.caption)
                                    .fontWeight(.medium)
                                
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(.green)
                                    .font(.caption)
                            }
                            
                            Text("Generated: \(orderTypeService.orderTypes.first?.createdAt.formatted(date: .abbreviated, time: .omitted) ?? "Unknown")")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                        
                        Spacer()
                        
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("\(orderTypeService.orderTypes.count)")
                                .font(.title3)
                                .fontWeight(.bold)
                                .foregroundColor(.blue)
                            
                            Text("types")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                    
                    HStack {
                        Text("Last updated: \(orderTypeService.orderTypes.first?.updatedAt.formatted(date: .abbreviated, time: .shortened) ?? "Unknown")")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        
                        Spacer()
                        
                        Button("View All") {
                            showingOrderTypesList = true
                        }
                        .font(.caption2)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.blue.opacity(0.1))
                        .foregroundColor(.blue)
                        .cornerRadius(4)
                    }
                }
                .padding(12)
                .background(Color(.systemGray6))
                .cornerRadius(8)
            }
        }
        .sheet(isPresented: $showingOrderTypesList) {
            OrderTypesListView(
                configuration: configuration,
                orderTypeService: orderTypeService
            )
        }
    }
}

struct OrderTypesListView: View {
    let configuration: BIAPIConfiguration
    let orderTypeService: OrderTypeService
    
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                // Header with info
                VStack(spacing: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Order Types")
                                .font(.title2)
                                .fontWeight(.bold)
                            
                            Text(configuration.configurationName)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        
                        Spacer()
                        
                        VStack(alignment: .trailing, spacing: 4) {
                            Text("\(orderTypeService.orderTypes.count)")
                                .font(.title2)
                                .fontWeight(.bold)
                                .foregroundColor(.blue)
                            
                            Text("types")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                    
                    if let firstOrderType = orderTypeService.orderTypes.first {
                        HStack {
                            Text("Generated: \(firstOrderType.createdAt.formatted(date: .abbreviated, time: .omitted))")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                            
                            Spacer()
                            
                            Text("Last updated: \(firstOrderType.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .padding()
                .background(Color(.systemBackground))
                
                Divider()
                
                // Order Types List
                if orderTypeService.isLoading {
                    VStack(spacing: 16) {
                        ProgressView()
                            .scaleEffect(1.2)
                        
                        Text("Loading order types...")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if orderTypeService.orderTypes.isEmpty {
                    VStack(spacing: 16) {
                        Image(systemName: "list.bullet")
                            .font(.title)
                            .foregroundColor(.gray)
                        
                        Text("No Order Types")
                            .font(.headline)
                            .foregroundColor(.primary)
                        
                        Text("Generate order types to see them here")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(orderTypeService.orderTypes) { orderType in
                                OrderTypeDetailRowView(orderType: orderType)
                            }
                        }
                        .padding()
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }
}

struct OrderTypeDetailRowView: View {
    let orderType: OrderType
    
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(orderType.orderTypeName)
                    .font(.body)
                    .fontWeight(.medium)
                    .foregroundColor(.primary)
                
                HStack {
                    Text("Code: \(orderType.orderTypeNum)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    Spacer()
                    
                    Text("Updated: \(orderType.updatedAt.formatted(date: .abbreviated, time: .omitted))")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            
            Spacer()
            
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 16)
        .background(Color(.systemGray6))
        .cornerRadius(12)
    }
}

