import SwiftUI
import Foundation
import Supabase

struct HomePageView: View {
    @ObservedObject var authManager: AuthManager
    @ObservedObject var configurationService: BIAPIConfigurationService
    @ObservedObject var userProfileService: UserProfileService
    @ObservedObject var orderTypeMappingService: OrderTypeMappingService
    @Binding var isOnboardingActive: Bool
    @StateObject private var salesService: SalesDataService
    @State private var selectedDate = Date()
    @State private var lastActiveConfigurationId: UUID?
    @State private var showingConfigMenu = false
    @State private var dateChangeTask: Task<Void, Never>? = nil
    
    // Location filtering
    @State private var selectedLocationFilter: String? = nil
    @State private var selectedLocationName: String? = nil
    
    // Progress view states for refresh operations
    @State private var showingProgress: Bool = false
    @State private var progressCompleted: Int = 0
    @State private var progressTotal: Int = 0
    
    // Onboarding state
    @State private var showingOnboarding: Bool = false
    
    init(authManager: AuthManager, configurationService: BIAPIConfigurationService, userProfileService: UserProfileService, orderTypeMappingService: OrderTypeMappingService, isOnboardingActive: Binding<Bool>) {
        self.authManager = authManager
        self.configurationService = configurationService
        self.userProfileService = userProfileService
        self.orderTypeMappingService = orderTypeMappingService
        self._isOnboardingActive = isOnboardingActive
        
        // Initialize Supabase client
        let supabase = SupabaseConfig.createClient()
        
        // Initialize SalesDataService with Supabase client, mapping service and user profile service
        self._salesService = StateObject(wrappedValue: SalesDataService(supabase: supabase, orderTypeMappingService: orderTypeMappingService, userProfileService: userProfileService))
    }
    
    // MARK: - Subviews

    private var background: some View {
        LinearGradient(
            gradient: Gradient(colors: [
                Color(.systemBackground),
                Color(.systemGray6)
            ]),
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
    }

    @ViewBuilder
    private func mainScroll(geometry: GeometryProxy) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                HeaderView(
                    user: authManager.currentUser,
                    activeConfiguration: configurationService.activeConfiguration,
                    authManager: authManager,
                    configurationService: configurationService,
                    showingConfigMenu: $showingConfigMenu
                )
                
                // Location Filter Chip
                if let selectedLocationName = selectedLocationName {
                    HStack {
                        HStack(spacing: 6) {
                            Image(systemName: "location.fill")
                                .font(.caption2)
                                .foregroundColor(.white)
                            
                            Text(selectedLocationName)
                                .font(DesignSystem.Typography.labelMedium)
                                .foregroundColor(.white)
                                .lineLimit(1)
                            
                            Button {
                                clearLocationFilter()
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.caption)
                                    .foregroundColor(.white.opacity(0.8))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            LinearGradient(
                                colors: [.orange, .orange.opacity(0.8)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .cornerRadius(20)
                        .shadow(color: .orange.opacity(0.3), radius: 4, x: 0, y: 2)
                        
                        Spacer()
                    }
                    .padding(.horizontal, DesignSystem.Spacing.lg)
                    .padding(.bottom, DesignSystem.Spacing.sm)
                    .transition(.asymmetric(
                        insertion: .move(edge: .top).combined(with: .opacity),
                        removal: .move(edge: .top).combined(with: .opacity)
                    ))
                    .animation(.easeInOut(duration: 0.3), value: selectedLocationName)
                }

                // Progress Bar (when refreshing data)
                if showingProgress {
                    progressBarView
                }

                // Check if user has no configurations
                if configurationService.configurations.isEmpty && !configurationService.isLoading {
                    noConfigurationView
                } else {
                    VStack(spacing: DesignSystem.Layout.sectionSpacing) {
                        DatePickerSection(selectedDate: $selectedDate) {
                            Task { await loadSalesData() }
                        }

                    SalesChartView(
                        salesData: salesService.dailySales,
                        previousDayData: salesService.previousDayData,
                        isLoading: salesService.isLoading,
                        error: salesService.errorMessage,
                        selectedDate: selectedDate,
                        isFromCache: salesService.isFromCache,
                        lastCacheUpdate: salesService.lastCacheUpdate,
                        locationCount: salesService.locationCount,
                        onRefresh: { await refreshSalesData() },
                        salesDataService: salesService,
                        configuration: configurationService.activeConfiguration,
                        userProfileService: userProfileService,
                        availableHeight: geometry.size.height
                    )

                    TopLocationsCard(
                        salesDataService: salesService,
                        selectedDate: selectedDate,
                        configuration: configurationService.activeConfiguration,
                        onLocationFilter: { locRef, locationName in
                            selectedLocationFilter = locRef
                            selectedLocationName = locationName
                            Task { await loadFilteredData() }
                        }
                    )

                    SevenDaysSalesChartView(
                        salesData: salesService.sevenDaysSalesData,
                        isLoading: salesService.isLoading
                    )
                    
                    HourlySalesChartCard(
                        hourlyData: salesService.hourlySalesData,
                        isLoading: salesService.isLoading,
                        selectedDate: selectedDate
                    )

                    OrderTypeDailySalesCard(
                        salesDataService: salesService,
                        selectedDate: selectedDate,
                        configuration: configurationService.activeConfiguration,
                        isLoading: salesService.isLoadingOrderTypes,
                        selectedLocationFilter: selectedLocationFilter
                    )
                }
                .standardPadding()
                .padding(.bottom, DesignSystem.Spacing.sm)
                }
            }
        }
    }

    private var configMenuOverlay: some View {
        VStack {
            Spacer().frame(height: 85)
            HStack {
                Spacer()
                ConfigurationDropdownMenu(
                    configurations: configurationService.configurations,
                    activeConfiguration: configurationService.activeConfiguration,
                    onConfigurationSelected: { config in
                        Task {
                            let _ = await configurationService.setActiveConfiguration(config)
                            withAnimation(DesignSystem.Animation.quick) { showingConfigMenu = false }
                        }
                    }
                )
                .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.large))
                .overlay(
                    RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.large)
                        .stroke(Color(.systemGray4).opacity(0.3), lineWidth: 0.5)
                )
                .shadow(color: .black.opacity(0.12), radius: 16, x: 0, y: 8)
                .frame(width: 260)
                .scaleEffect(showingConfigMenu ? 1 : 0.94)
                .opacity(showingConfigMenu ? 1 : 0)
                .animation(DesignSystem.Animation.spring, value: showingConfigMenu)

                Spacer().frame(width: DesignSystem.Spacing.lg)
            }
            Spacer()
        }
        .background(
            Color.black.opacity(0.2)
                .contentShape(Rectangle())
                .onTapGesture { withAnimation(DesignSystem.Animation.quick) { showingConfigMenu = false } }
        )
        .zIndex(9999)
    }


    var body: some View {
        NavigationView {
            ZStack {
                background
                GeometryReader { geometry in
                    mainScroll(geometry: geometry)
                }
                if showingConfigMenu { configMenuOverlay }
                
            }
        }
        .animation(.easeInOut(duration: 0.3), value: showingOnboarding)
        .fullScreenCover(isPresented: $showingOnboarding) {
            OnboardingView(
                configurationService: configurationService,
                authManager: authManager,
                onDismiss: {
                    showingOnboarding = false
                    isOnboardingActive = false
                    // Reload configurations when onboarding is dismissed
                    Task {
                        if let userId = authManager.currentUser?.id.uuidString {
                            await configurationService.loadConfigurations(userId: userId)
                            
                            // If a new configuration was created, load data for it
                            if let newActiveConfig = configurationService.activeConfiguration {
                                print("🔄 [HOME] New configuration created, loading data...")
                                await loadSalesData()
                                await salesService.loadOrderTypeData(for: selectedDate, configuration: newActiveConfig, locationFilter: selectedLocationFilter)
                            }
                        }
                    }
                }
            )
        }
        .task {
            await initializeData()
        }
        .onChange(of: selectedDate) { _, _ in
            // Debounce rapid date changes to avoid extra loads
            dateChangeTask?.cancel()
            let currentDate = selectedDate
            dateChangeTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 200_000_000) // 200ms
                if !Task.isCancelled && currentDate == selectedDate {
                    await loadSalesData()
                    let haptic = UIImpactFeedbackGenerator(style: .light)
                    haptic.impactOccurred()
                }
            }
        }
        .onChange(of: configurationService.activeConfiguration) { oldValue, newValue in
            // Unified configuration change handler to avoid duplications
            let oldId = oldValue?.id
            let newId = newValue?.id
            
            // Check if configuration ID actually changed
            if let newId = newId, newId != lastActiveConfigurationId {
                print("🔄 [HOME] Configuration changed from \(oldId?.uuidString ?? "nil") to \(newId.uuidString)")
                lastActiveConfigurationId = newId
                
                // Check if this is the initial load (oldValue == nil) or during app session
                let isInitialLoad = (oldValue == nil)
                let isPropertyChange = oldValue != nil && newValue != nil && 
                    (oldValue!.configurationName != newValue!.configurationName || 
                     oldValue!.orgIdentifier != newValue!.orgIdentifier)
                
                if isInitialLoad {
                    print("🔄 [HOME] Initial configuration load - using normal loadSalesData flow")
                    // Don't perform any additional actions for initial load
                    // The normal flow will handle it
                } else {
                    let reason = isPropertyChange ? "Configuration properties changed" : "Configuration changed during app session"
                    print("🔄 [HOME] \(reason) - loading from cache only")
                    
                    if isPropertyChange {
                        print("🔄 [HOME] Old: \(oldValue!.configurationName) (\(oldValue!.orgIdentifier))")
                        print("🔄 [HOME] New: \(newValue!.configurationName) (\(newValue!.orgIdentifier))")
                    }
                    
                    Task {
                        // Load order type mappings for the new configuration (only if ID changed)
                        if oldId != newId {
                            await orderTypeMappingService.loadMappings(for: newId)
                        }
                        
                        // Load data from cache only - NO automatic API calls
                        await loadSalesData()
                        
                        await MainActor.run {
                            print("🔄 [HOME] Configuration change completed - loaded from cache only")
                            print("🔄 [HOME] Use refresh button to fetch fresh data from Oracle API")
                        }
                    }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .salesDataUpdated)) { _ in
            print("📢 [HOME] Received salesDataUpdated notification - data updated from cache")
            print("📢 [HOME] Current salesData: \(salesService.dailySales?.totalSales ?? 0)")
            print("📢 [HOME] Current locationCount: \(salesService.locationCount)")
            
            // NO automatic API calls - just update UI with cached data
            // The notification is sent when data is updated from cache or manual refresh
            print("📢 [HOME] Data updated - no automatic API calls needed")
        }

    }
    
    // MARK: - Private Methods
    
    @MainActor
    private func initializeData() async {
        print("🚀 [HOME] initializeData called")
        // Load configurations first
        if let userId = authManager.currentUser?.id.uuidString {
            print("🚀 [HOME] Loading configurations for user: \(userId)")
            await configurationService.loadConfigurations(userId: userId)
            // Initialize sales service with user ID
            await salesService.initialize(userId: userId)
            
            // Load user profile
            print("🚀 [HOME] Loading user profile")
            await userProfileService.loadCurrentUserProfile()
        }
        
        // Load initial sales data
        await loadSalesData()
        
        // Load order type data for the active configuration
        // NOTE: loadOrderTypeData() will automatically load mappings internally, no need to call twice
        if let activeConfig = configurationService.activeConfiguration {
            await salesService.loadOrderTypeData(for: selectedDate, configuration: activeConfig, locationFilter: selectedLocationFilter)
        }
    }
    
    @MainActor
    private func loadSalesData() async {
        guard let activeConfig = configurationService.activeConfiguration else {
            print("❌ [HOME] No active configuration found - cannot load sales data")
            salesService.errorMessage = "No active configuration found. Please create a configuration first."
            return
        }
        
        print("✅ [HOME] Loading sales data with configuration: \(activeConfig.configurationName) (org: \(activeConfig.orgIdentifier))")
        
        await salesService.loadDailySales(
            for: selectedDate,
            configuration: activeConfig,
            locationFilter: selectedLocationFilter
        )
        
        // Load hourly sales data
        await salesService.loadHourlySalesData(
            for: selectedDate,
            configuration: activeConfig,
            locationFilter: selectedLocationFilter
        )
    }
    
    @MainActor
    private func refreshSalesData() async {
        guard let activeConfig = configurationService.activeConfiguration else {
            print("❌ [HOME] No active configuration found - cannot refresh sales data")
            salesService.errorMessage = "No active configuration found. Please create a configuration first."
            return
        }
        
        print("🔄 [HOME] Refresh button pressed - forcing API call")
        
        // Show progress view for refresh operations
        showingProgress = true
        progressCompleted = 0
        progressTotal = 0
        
        // Force API call to refresh data, ignoring cache
        await salesService.refreshFromAPI(
            for: selectedDate,
            configuration: activeConfig,
            locationFilter: selectedLocationFilter,
            progressCallback: { completed, total in
                Task { @MainActor in
                    progressCompleted = completed
                    progressTotal = total
                }
            }
        )
        
        // Hide progress view
        showingProgress = false
        
        // After refreshing sales data, also refresh order type and hourly data
        await salesService.loadOrderTypeData(for: selectedDate, configuration: activeConfig, locationFilter: selectedLocationFilter)
        await salesService.loadHourlySalesData(for: selectedDate, configuration: activeConfig, locationFilter: selectedLocationFilter)
    }
    
    @MainActor
    private func loadFilteredData() async {
        guard let activeConfig = configurationService.activeConfiguration else {
            salesService.errorMessage = "No active configuration found"
            return
        }
        
        print("🔍 [HOME] Loading filtered data for location: \(selectedLocationFilter ?? "nil")")
        
        // Load data with location filter
        await salesService.loadDailySales(
            for: selectedDate,
            configuration: activeConfig,
            locationFilter: selectedLocationFilter
        )
        
        await salesService.loadHourlySalesData(
            for: selectedDate,
            configuration: activeConfig,
            locationFilter: selectedLocationFilter
        )
        
        await salesService.loadOrderTypeData(
            for: selectedDate, 
            configuration: activeConfig,
            locationFilter: selectedLocationFilter
        )
    }
    
    @MainActor
    private func clearLocationFilter() {
        print("🔍 [HOME] Clearing location filter - loading all data from cache")
        selectedLocationFilter = nil
        selectedLocationName = nil
        Task { await loadAllData() }
    }
    
    private func loadAllData() async {
        guard let activeConfig = configurationService.activeConfiguration else {
            salesService.errorMessage = "No active configuration found"
            return
        }
        
        print("🔍 [HOME] Loading all data (filter cleared)")
        
        // Load all types of data without location filter
        await salesService.loadDailySales(
            for: selectedDate,
            configuration: activeConfig,
            locationFilter: nil
        )
        
        await salesService.loadHourlySalesData(
            for: selectedDate,
            configuration: activeConfig,
            locationFilter: nil
        )
        
        await salesService.loadOrderTypeData(
            for: selectedDate,
            configuration: activeConfig,
            locationFilter: nil
        )
    }
    
    
    // NOTE: refreshOrderTypeData() removed - order types now update automatically with sales refresh
    
    // MARK: - Progress Bar View
    
    private var progressBarView: some View {
        VStack(spacing: DesignSystem.Spacing.sm) {
            HStack {
                Text("Processing Locations")
                    .font(DesignSystem.Typography.bodyMedium)
                    .foregroundColor(.secondary)
                
                Spacer()
                
                Text("\(progressCompleted) / \(progressTotal)")
                    .font(DesignSystem.Typography.bodySmall)
                    .foregroundColor(.secondary)
                    .monospacedDigit()
            }
            
            ProgressView(value: Double(progressCompleted), total: Double(progressTotal))
                .progressViewStyle(LinearProgressViewStyle())
                .animation(.easeInOut(duration: 0.3), value: progressCompleted)
        }
        .padding(.horizontal, DesignSystem.Spacing.lg)
        .padding(.vertical, DesignSystem.Spacing.md)
        .background(Color(.systemBackground))
        .cornerRadius(12)
        .shadow(color: .black.opacity(0.05), radius: 8, x: 0, y: 2)
        .padding(.horizontal, DesignSystem.Spacing.md)
    }
    
    // MARK: - No Configuration View
    
    private var noConfigurationView: some View {
        VStack(spacing: DesignSystem.Spacing.lg) {
            Spacer()
            
            VStack(spacing: DesignSystem.Spacing.md) {
                Image(systemName: "server.rack")
                    .font(.system(size: 60))
                    .foregroundColor(.secondary)
                
                VStack(spacing: DesignSystem.Spacing.sm) {
                    Text("No BIAPI Configuration")
                        .font(DesignSystem.Typography.headlineMedium)
                        .fontWeight(.semibold)
                        .foregroundColor(.primary)
                    
                    Text("You need to create a BIAPI configuration to view sales data")
                        .font(DesignSystem.Typography.bodyMedium)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, DesignSystem.Spacing.lg)
                }
                
                Button(action: {
                    print("🎯 [HOME] Create Configuration button tapped")
                    showingOnboarding = true
                    isOnboardingActive = true
                    print("🎯 [HOME] showingOnboarding: \(showingOnboarding), isOnboardingActive: \(isOnboardingActive)")
                }) {
                    HStack(spacing: DesignSystem.Spacing.sm) {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 16))
                        Text("Create Configuration")
                            .font(DesignSystem.Typography.labelLarge)
                            .fontWeight(.medium)
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, DesignSystem.Spacing.lg)
                    .padding(.vertical, DesignSystem.Spacing.md)
                    .background(
                        LinearGradient(
                            colors: [.blue, .blue.opacity(0.8)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .cornerRadius(12)
                    .shadow(color: .blue.opacity(0.3), radius: 4, x: 0, y: 2)
                }
                .buttonStyle(.plain)
            }
            
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
    }

}

// MARK: - Date Picker Section

struct DatePickerSection: View {
    @Binding var selectedDate: Date
    let onDateChanged: () -> Void
    @State private var showingDatePicker = false
    
    /// Check if we can go to the next day (not beyond today)
    private var canGoToNextDay: Bool {
        guard let nextDay = Calendar.current.date(byAdding: .day, value: 1, to: selectedDate) else {
            return false
        }
        return nextDay <= Date()
    }
    
    /// Format date without year for compact display
    private var formattedDate: String {
        return UIFormatters.dayMonth.string(from: selectedDate)
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSystem.Spacing.sm) {
            HStack {
                Text("Sales Date")
                    .font(DesignSystem.Typography.headlineMedium)
                    .foregroundColor(.primary)

                Spacer()
            }

            HStack(spacing: 8) {
                // Previous day button
                Button(action: {
                    if let previousDay = Calendar.current.date(byAdding: .day, value: -1, to: selectedDate) {
                        selectedDate = previousDay
                    }
                }) {
                    Image(systemName: "minus")
                        .font(DesignSystem.Typography.labelLarge)
                        .foregroundColor(.primary)
                        .frame(width: DesignSystem.Layout.minimumTouchTarget, height: DesignSystem.Layout.minimumTouchTarget)
                        .background(Color(.systemGray5))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Previous day")

                Button(action: {
                    showingDatePicker = true
                }) {
                    Text(formattedDate)
                        .font(DesignSystem.Typography.bodyMedium)
                        .foregroundColor(.primary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color(.systemGray5))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .sheet(isPresented: $showingDatePicker) {
                    NavigationView {
                        VStack {
                            DatePicker(
                                "Select Date",
                                selection: $selectedDate,
                                in: ...Date(),
                                displayedComponents: [.date]
                            )
                            .datePickerStyle(.graphical)
                            .onChange(of: selectedDate) { oldValue, newValue in
                                onDateChanged()
                                showingDatePicker = false
                            }
                        }
                        .navigationTitle("Select Date")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .navigationBarTrailing) {
                                Button("Done") {
                                    showingDatePicker = false
                                }
                            }
                        }
                    }
                }
                
                // Next day button (disabled if selected date is today)
                Button(action: {
                    if let nextDay = Calendar.current.date(byAdding: .day, value: 1, to: selectedDate),
                       nextDay <= Date() {
                        selectedDate = nextDay
                    }
                }) {
                    Image(systemName: "plus")
                        .font(DesignSystem.Typography.labelLarge)
                        .foregroundColor(canGoToNextDay ? .primary : .secondary)
                        .frame(width: DesignSystem.Layout.minimumTouchTarget, height: DesignSystem.Layout.minimumTouchTarget)
                        .background(Color(.systemGray5))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canGoToNextDay)
                .accessibilityLabel("Next day")

                Spacer()

                // Quick date buttons
                HStack(spacing: 6) {
                    QuickDateButton(title: "Today", isSelected: Calendar.current.isDateInToday(selectedDate)) {
                        selectedDate = Date()
                    }

                    QuickDateButton(title: "Yesterday", isSelected: Calendar.current.isDateInYesterday(selectedDate)) {
                        selectedDate = Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date()
                    }
                }
            }
        }
        .compactCardStyle()
    }
}

struct QuickDateButton: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(DesignSystem.Typography.labelLarge)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    Capsule()
                        .fill(isSelected ? Color.accentColor : Color(.systemGray5))
                )
                .foregroundColor(isSelected ? .white : .primary)
        }
        .buttonStyle(.plain)
        .frame(height: DesignSystem.Layout.smallButtonHeight)
        .accessibilityLabel(title)
    }
}

// MARK: - Configuration Dropdown Menu

struct ConfigurationDropdownMenu: View {
    let configurations: [BIAPIConfiguration]
    let activeConfiguration: BIAPIConfiguration?
    let onConfigurationSelected: (BIAPIConfiguration) -> Void
    
    var body: some View {
        VStack(spacing: 0) {
            // Header del menu
            menuHeader
            
            // Lista configurazioni
            configurationList
        }
    }
    
    private var menuHeader: some View {
        HStack {
            Text("Switch Configuration")
                .font(DesignSystem.Typography.headlineSmall)
                .foregroundColor(.primary)
            Spacer()
        }
        .padding(.horizontal, DesignSystem.Spacing.lg)
        .padding(.vertical, DesignSystem.Spacing.md)
        .background(Color(.systemGray6).opacity(0.3))
    }
    
    private var configurationList: some View {
        VStack(spacing: 0) {
            ForEach(configurations) { config in
                ConfigurationRow(
                    configuration: config,
                    isActive: config.id == activeConfiguration?.id,
                    onTap: {
                        // Haptic feedback per selezione
                        let impactFeedback = UIImpactFeedbackGenerator(style: .light)
                        impactFeedback.impactOccurred()
                        
                        onConfigurationSelected(config)
                    }
                )
                
                if config.id != configurations.last?.id {
                    Divider()
                        .padding(.horizontal, DesignSystem.Spacing.lg)
                }
            }
        }
        .padding(.vertical, DesignSystem.Spacing.xs)
    }
}

// MARK: - Configuration Row

struct ConfigurationRow: View {
    let configuration: BIAPIConfiguration
    let isActive: Bool
    let onTap: () -> Void
    
    var body: some View {
        Button(action: onTap) {
            HStack(spacing: DesignSystem.Spacing.md) {
                // Indicatore di stato
                Circle()
                    .fill(isActive ? Color.blue : Color(.systemGray4))
                    .frame(width: 8, height: 8)
                
                // Informazioni configurazione
                VStack(alignment: .leading, spacing: 2) {
                    Text(configuration.configurationName)
                        .font(DesignSystem.Typography.bodyMedium)
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    
                    Text(configuration.orgIdentifier)
                        .font(DesignSystem.Typography.labelMedium)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                
                Spacer()
                
                // Checkmark per configurazione attiva
                if isActive {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(.blue)
                }
            }
            .padding(.horizontal, DesignSystem.Spacing.lg)
            .padding(.vertical, DesignSystem.Spacing.md)
            .background(isActive ? Color.blue.opacity(0.08) : Color.clear)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Configuration: \(configuration.configurationName)")
        .accessibilityHint("Double tap to select this configuration")
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

// MARK: - Top Locations Card Component

struct TopLocationsCard: View {
    let salesDataService: SalesDataService
    let selectedDate: Date
    let configuration: BIAPIConfiguration?
    let onLocationFilter: ((String, String) -> Void)?
    
    @State private var topLocations: [LocationData] = []
    @State private var allLocations: [LocationData] = []
    @State private var isLoading = false
    @State private var selectedLocation: LocationData?
    @State private var searchText = ""
    
    // Computed property for filtered locations
    private var displayedLocations: [LocationData] {
        if searchText.isEmpty {
            return topLocations
        } else {
            return allLocations.filter { location in
                location.locationName.localizedCaseInsensitiveContains(searchText) ||
                location.locRef.localizedCaseInsensitiveContains(searchText)
            }
        }
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSystem.Spacing.md) {
            // Header
            Text(searchText.isEmpty ? "Top 3 Locations" : "Location Search")
                .font(DesignSystem.Typography.headlineSmall)
                .foregroundColor(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
            
            // Search Bar
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)
                    .font(.system(size: 14))
                
                TextField("Search by name or reference...", text: $searchText)
                    .textFieldStyle(PlainTextFieldStyle())
                    .font(DesignSystem.Typography.bodySmall)
                
                if !searchText.isEmpty {
                    Button(action: { searchText = "" }) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                            .font(.system(size: 14))
                    }
                }
            }
            .padding(.horizontal, DesignSystem.Spacing.md)
            .padding(.vertical, DesignSystem.Spacing.sm)
            .background(Color(.systemGray6))
            .cornerRadius(8)
            
            if isLoading {
                VStack(spacing: DesignSystem.Spacing.sm) {
                    ProgressView()
                        .scaleEffect(0.8)
                    Text("Loading top locations...")
                        .font(DesignSystem.Typography.bodySmall)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, DesignSystem.Spacing.md)
            } else if displayedLocations.isEmpty {
                VStack(spacing: DesignSystem.Spacing.sm) {
                    Image(systemName: "building.2")
                        .font(.system(size: 24))
                        .foregroundColor(.secondary)
                    
                    if !searchText.isEmpty {
                        Text("No locations found")
                            .font(DesignSystem.Typography.bodySmall)
                            .foregroundColor(.secondary)
                    } else {
                        // Check if we have sales data but no location breakdown (local cache scenario)
                        if let dailySales = salesDataService.dailySales, dailySales.totalSales > 0 && salesDataService.isFromCache {
                            Text("Location breakdown unavailable from local cache")
                                .font(DesignSystem.Typography.bodySmall)
                                .foregroundColor(.secondary)
                            Text("Use refresh to get location details")
                                .font(DesignSystem.Typography.labelSmall)
                                .foregroundColor(.secondary.opacity(0.7))
                                .multilineTextAlignment(.center)
                        } else {
                            Text("No location data available")
                                .font(DesignSystem.Typography.bodySmall)
                                .foregroundColor(.secondary)
                            Text("Try selecting a different date or use refresh to fetch data")
                                .font(DesignSystem.Typography.labelSmall)
                                .foregroundColor(.secondary.opacity(0.7))
                                .multilineTextAlignment(.center)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, DesignSystem.Spacing.md)
            } else {
                // Table Header
                HStack(spacing: DesignSystem.Spacing.md) {
                    Text("Location")
                        .font(DesignSystem.Typography.labelMedium)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Text("Sales")
                        .font(DesignSystem.Typography.labelMedium)
                        .foregroundColor(.secondary)
                        .frame(width: 120, alignment: .trailing)
                }
                .padding(.horizontal, DesignSystem.Spacing.lg)
                .padding(.vertical, DesignSystem.Spacing.xs)
                .background(Color(.systemGray5))
                .cornerRadius(8)
                
                // Location Rows (scrollable when searching)
                ScrollView {
                    LazyVStack(spacing: 1) {
                        ForEach(displayedLocations, id: \.locRef) { location in
                            // Tappable row with inline reference
                        HStack(alignment: .firstTextBaseline, spacing: DesignSystem.Spacing.md) {
                            HStack(spacing: DesignSystem.Spacing.xs) {
                                Text(location.locationName.isEmpty ? "Unknown Location" : location.locationName)
                                    .font(DesignSystem.Typography.bodySmall)
                                    .fontWeight(.medium)
                                        .foregroundColor(.accentColor)
                                    .lineLimit(1)
                                        .underline()

                                Text("(\(location.locRef))")
                                    .font(DesignSystem.Typography.labelSmall)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            Text(formatCurrency(location.salesAmount))
                                .font(DesignSystem.Typography.bodySmall)
                                .fontWeight(.semibold)
                                .foregroundColor(location.salesAmount > 0 ? .primary : .secondary)
                                .frame(width: 120, alignment: .trailing)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, DesignSystem.Spacing.lg)
                        .padding(.vertical, DesignSystem.Spacing.xs)
                        .background(Color(.systemBackground))
                            .contentShape(Rectangle())
                            .contextMenu {
                                Button {
                                    print("🔍 [TopLocationsCard] Filtering homepage for location: \(location.locationName) (Ref: \(location.locRef))")
                                    onLocationFilter?(location.locRef, location.locationName)
                                } label: {
                                    Label("Filtra Homepage", systemImage: "line.3.horizontal.decrease.circle")
                                }
                                
                                Button {
                                    print("🔍 [TopLocationsCard] Opening details for location: \(location.locationName) (Ref: \(location.locRef))")
                                    selectedLocation = location
                                } label: {
                                    Label("Dettagli Location", systemImage: "chart.bar.doc.horizontal")
                                }
                            }
                }
                    }
                }
                .frame(maxHeight: searchText.isEmpty ? nil : 200)
                .background(Color(.systemGray6))
                .cornerRadius(8)
            }
        }
        .compactCardStyle()
        .redacted(reason: isLoading ? .placeholder : [])
        .task {
            await loadTopLocations()
        }
        .onChange(of: selectedDate) { _, _ in
            Task {
                await loadTopLocations()
            }
        }
        .onChange(of: configuration?.id) { _, _ in
            Task {
                await loadTopLocations()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .salesDataUpdated)) { _ in
            print("📢 [TOP_LOCATIONS] Received salesDataUpdated notification - refreshing location data")
            Task {
                await loadTopLocations()
            }
        }
        .fullScreenCover(item: $selectedLocation) { location in
            if let configuration = configuration {
                // Create a proper DailySalesCacheByLocRef with the selected location data
                let locationCache = DailySalesCacheByLocRef(
                    orgIdentifier: configuration.orgIdentifier,
                    businessDate: selectedDate,
                    configurationId: configuration.id,
                    apiResponse: [
                        "dailyTotals": [
                            [
                                "locRef": location.locRef,
                                "locationName": location.locationName,
                                "revenueCenters": [["netSlsTtl": location.salesAmount]]
                            ]
                        ]
                    ]
                )
                
                TicketDetailView(
                    location: locationCache,
                    selectedDate: selectedDate,
                    configuration: configuration,
                    tokenService: salesDataService.tokenService,
                    onDismiss: {
                        selectedLocation = nil
                    }
                )
            }
        }
    }
    
    private func formatCurrency(_ amount: Double) -> String {
        return UIFormatters.currencyEUR.string(from: NSNumber(value: amount)) ?? "€0"
    }
    
    private func loadTopLocations() async {
        guard let configuration = configuration else {
            await MainActor.run {
                topLocations = []
                isLoading = false
            }
            return
        }
        
        await MainActor.run {
            isLoading = true
        }
        
        // Try Supabase cache first
        let cacheData = await salesDataService.getLocationBreakdown(
            for: selectedDate,
            configuration: configuration
        )

        if cacheData.isEmpty {
            // Step 2: Check local cache if enabled and extract location breakdown
            if configuration.localCacheEnabled {
                print("📦 [TOP_LOCATIONS] No Supabase cache, checking local cache for location breakdown...")
                
                // Get all local cache entries for this org and date
                let localCacheService = LocalTicketCacheService()
                let allLocalEntries = await localCacheService.getAllLocalCacheEntries(for: configuration.orgIdentifier)
                
                // Filter for the specific date and exclude SALES_SUMMARY
                let dateFormatter = DateFormatter()
                dateFormatter.dateFormat = "yyyy-MM-dd"
                let dateString = dateFormatter.string(from: selectedDate)
                let locationEntries = allLocalEntries.filter { 
                    $0.busDt == dateString && $0.locRef != "SALES_SUMMARY" 
                }
                
                if !locationEntries.isEmpty {
                    print("📦 [TOP_LOCATIONS] ✅ Found \(locationEntries.count) location entries in local cache")
                    
                    // Create location data by aggregating guest checks for each location
                    var locationDataArray: [LocationData] = []
                    
                    for entry in locationEntries {
                        let totalSales = entry.guestChecks.reduce(0) { $0 + $1.chkTtl }
                        let locationData = LocationData(
                            locRef: entry.locRef,
                            salesAmount: totalSales,
                            locationName: entry.locRef // Use locRef as name since we don't have location names in cache
                        )
                        locationDataArray.append(locationData)
                    }
                    
                    print("📦 [TOP_LOCATIONS] ✅ Created \(locationDataArray.count) location data entries from local cache")
                    
                    // Sort by sales amount and get top 3
                    let sortedLocations = locationDataArray.sorted { $0.salesAmount > $1.salesAmount }
                    
                    await MainActor.run {
                        topLocations = Array(sortedLocations.prefix(3))
                        allLocations = sortedLocations
                        isLoading = false
                    }
                    return
                } else {
                    print("📦 [TOP_LOCATIONS] ❌ No location entries found in local cache for date: \(dateString)")
                }
            }
            
            // No cache available for this date/config: show empty state
            print("📦 [TOP_LOCATIONS] No cached data found - showing empty state (use refresh button for API data)")
            await MainActor.run {
                topLocations = []
                allLocations = []
                isLoading = false
            }
        } else {
            await MainActor.run {
                if let firstCache = cacheData.first {
                    let allLocationData = firstCache.extractLocationData()
                    let sortedLocations = allLocationData.sorted { $0.salesAmount > $1.salesAmount }
                    topLocations = Array(sortedLocations.prefix(3))
                    allLocations = sortedLocations
                } else {
                    topLocations = []
                    allLocations = []
                }
                isLoading = false
            }
        }
    }
}

// MARK: - Order Type Daily Sales Card Component

struct OrderTypeDailySalesCard: View {
    let salesDataService: SalesDataService
    let selectedDate: Date
    let configuration: BIAPIConfiguration?
    let isLoading: Bool
    let selectedLocationFilter: String?
    
    @State private var orderTypes: [OrderTypeAggregated] = []
    @State private var errorMessage: String?
    
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSystem.Spacing.md) {
            // Header
            HStack {
                Text("Order Type Sales")
                    .font(DesignSystem.Typography.headlineSmall)
                    .foregroundColor(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                
                if salesDataService.orderTypesFromCache {
                    Image(systemName: "clock.arrow.trianglehead.2.counterclockwise.rotate.90")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
                
                // NOTE: Refresh button removed - order types now update automatically with sales refresh
            }
            
            if isLoading {
                VStack(spacing: DesignSystem.Spacing.sm) {
                    ProgressView()
                        .scaleEffect(0.8)
                    Text("Loading order type data...")
                        .font(DesignSystem.Typography.bodySmall)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, DesignSystem.Spacing.md)
                
            } else if let errorMessage = errorMessage {
                VStack(spacing: DesignSystem.Spacing.sm) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 24))
                        .foregroundColor(.orange)
                    Text(errorMessage)
                        .font(DesignSystem.Typography.bodySmall)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, DesignSystem.Spacing.md)
                
            } else if orderTypes.isEmpty {
                VStack(spacing: DesignSystem.Spacing.sm) {
                    Image(systemName: "chart.bar")
                        .font(.system(size: 24))
                        .foregroundColor(.secondary)
                    
                    // Check if we have Quarter Hour API enabled but no data yet
                    if configuration?.useQuarterHourForSales == true && (salesDataService.lastOrderTypeCacheUpdate == nil || salesDataService.orderTypeData.isEmpty) {
                        Text("No order type data found for this date")
                            .font(DesignSystem.Typography.bodySmall)
                            .foregroundColor(.secondary)
                        Text("Data will appear after refresh")
                            .font(DesignSystem.Typography.labelSmall)
                            .foregroundColor(.secondary.opacity(0.7))
                            .multilineTextAlignment(.center)
                    }
                    // Check if we have sales data but no order types (local cache scenario)
                    else if salesDataService.dailySales?.totalSales ?? 0 > 0 && salesDataService.isFromCache {
                        Text("Order types unavailable from local cache")
                            .font(DesignSystem.Typography.bodySmall)
                            .foregroundColor(.secondary)
                        Text("Use refresh to get detailed breakdown")
                            .font(DesignSystem.Typography.labelSmall)
                            .foregroundColor(.secondary.opacity(0.7))
                            .multilineTextAlignment(.center)
                    } else {
                        Text("No order type data found for this date")
                            .font(DesignSystem.Typography.bodySmall)
                            .foregroundColor(.secondary)
                        Text("Try selecting a different date or use refresh to fetch data")
                            .font(DesignSystem.Typography.labelSmall)
                            .foregroundColor(.secondary.opacity(0.7))
                            .multilineTextAlignment(.center)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, DesignSystem.Spacing.md)
                
            } else {
                // Order Type Bar Chart
                VStack(spacing: DesignSystem.Spacing.sm) {
                    // Chart Header
                    HStack {
                        Text("Order Type")
                            .font(DesignSystem.Typography.labelMedium)
                            .foregroundColor(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        
                        Text("Sales")
                            .font(DesignSystem.Typography.labelMedium)
                            .foregroundColor(.secondary)
                            .frame(width: 80, alignment: .trailing)
                        
                        Text("Tickets")
                            .font(DesignSystem.Typography.labelMedium)
                            .foregroundColor(.secondary)
                            .frame(width: 60, alignment: .trailing)
                    }
                    .padding(.horizontal, DesignSystem.Spacing.md)
                    .padding(.vertical, DesignSystem.Spacing.xs)
                    .background(Color(.systemGray5))
                    .cornerRadius(8)
                    
                    // Calculate max sales for bar chart scaling
                    let maxSales = orderTypes.map(\.totalSales).max() ?? 1.0
                    
                    // Order Type Rows with Bar Chart
                    VStack(spacing: 2) {
                        ForEach(Array(orderTypes.prefix(8).enumerated()), id: \.element.orderType) { index, orderType in
                            VStack(spacing: 4) {
                                // Order Type Row
                                HStack(spacing: DesignSystem.Spacing.md) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(orderType.orderType)
                                            .font(DesignSystem.Typography.bodySmall)
                                            .fontWeight(.medium)
                                            .foregroundColor(.primary)
                                            .lineLimit(1)
                                        
                                        // Bar Chart
                                        GeometryReader { geometry in
                                            HStack(spacing: 0) {
                                                Rectangle()
                                                    .fill(LinearGradient(
                                                        gradient: Gradient(colors: [
                                                            Color.blue.opacity(0.8),
                                                            Color.blue.opacity(0.6)
                                                        ]),
                                                        startPoint: .leading,
                                                        endPoint: .trailing
                                                    ))
                                                    .frame(width: geometry.size.width * CGFloat(orderType.totalSales / maxSales))
                                                
                                                Spacer(minLength: 0)
                                            }
                                        }
                                        .frame(height: 6)
                                        .background(Color(.systemGray5))
                                        .cornerRadius(3)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    
                                    Text(formatCurrency(orderType.totalSales))
                                        .font(DesignSystem.Typography.bodySmall)
                                        .fontWeight(.semibold)
                                        .foregroundColor(orderType.totalSales > 0 ? .primary : .secondary)
                                        .frame(width: 80, alignment: .trailing)
                                        .lineLimit(1)
                                    
                                    Text("\(orderType.ticketCount)")
                                        .font(DesignSystem.Typography.bodySmall)
                                        .foregroundColor(.secondary)
                                        .frame(width: 60, alignment: .trailing)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, DesignSystem.Spacing.md)
                                .padding(.vertical, DesignSystem.Spacing.sm)
                                .background(Color(.systemBackground))
                            }
                        }
                    }
                    .background(Color(.systemGray6))
                    .cornerRadius(8)
                    
                    // Show total if we have data
                    if !orderTypes.isEmpty {
                        HStack {
                            Text("Total (\(orderTypes.count) types)")
                                .font(DesignSystem.Typography.labelMedium)
                                .foregroundColor(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            
                            let totalSales = orderTypes.reduce(0) { $0 + $1.totalSales }
                            let totalTickets = orderTypes.reduce(0) { $0 + $1.ticketCount }
                            
                            Text(formatCurrency(totalSales))
                                .font(DesignSystem.Typography.bodySmall)
                                .fontWeight(.bold)
                                .foregroundColor(.primary)
                                .frame(width: 80, alignment: .trailing)
                            
                            Text("\(totalTickets)")
                                .font(DesignSystem.Typography.bodySmall)
                                .fontWeight(.semibold)
                                .foregroundColor(.secondary)
                                .frame(width: 60, alignment: .trailing)
                        }
                        .padding(.horizontal, DesignSystem.Spacing.md)
                        .padding(.vertical, DesignSystem.Spacing.xs)
                        .background(Color(.systemGray5))
                        .cornerRadius(8)
                    }
                }
            }
        }
        .compactCardStyle()
        .redacted(reason: isLoading ? .placeholder : [])
        .task {
            await loadOrderTypeData()
        }
        .onChange(of: selectedDate) { _, _ in
            Task {
                await loadOrderTypeData()
            }
        }
        .onChange(of: configuration?.id) { _, _ in
            Task {
                await loadOrderTypeData()
            }
        }
        .onChange(of: selectedLocationFilter) { _, _ in
            Task {
                await loadOrderTypeData()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .salesDataUpdated)) { _ in
            Task {
                await loadOrderTypeData()
            }
        }
    }
    
    private func formatCurrency(_ amount: Double) -> String {
        return UIFormatters.currencyEUR.string(from: NSNumber(value: amount)) ?? "€0"
    }
    
    private func loadOrderTypeData() async {
        guard let configuration = configuration else {
            await MainActor.run {
                orderTypes = []
                errorMessage = nil
            }
            return
        }
        
        await MainActor.run {
            errorMessage = nil
        }
        
        // Load order type data using the SalesDataService
        await salesDataService.loadOrderTypeData(for: selectedDate, configuration: configuration, locationFilter: selectedLocationFilter)
        
        await MainActor.run {
            // Update local state from the service
            orderTypes = salesDataService.orderTypeData
            
            // Handle empty data case
            if orderTypes.isEmpty && !isLoading {
                errorMessage = "No order type data found for this date"
            }
        }
    }
}

