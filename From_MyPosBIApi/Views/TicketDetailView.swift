import SwiftUI
import Foundation
import Supabase

// Helper struct for sheet presentation
struct TicketDetailItem: Identifiable {
    let id = UUID()
    let ticket: TicketDetail
}

// Helper struct for tickets with display names
struct TicketDetailWithDisplay: Identifiable {
    let ticket: TicketDetail
    var orderTypeDisplayName: String?
    
    var id: Int { ticket.id }
    var chkNum: Int { ticket.chkNum }
    var clsdFlag: Bool { ticket.clsdFlag }
    var clsdLcl: String { ticket.clsdLcl }
    var otNum: Int { ticket.otNum }
    var chkTtl: Double { ticket.chkTtl }
    var configurationId: UUID? { ticket.configurationId }
    
    // Computed properties for display
    var formattedClsdTime: String { ticket.formattedClsdTime }
    var statusIcon: String { ticket.statusIcon }
    var statusColor: String { ticket.statusColor }
    
    init(ticket: TicketDetail) {
        self.ticket = ticket
        self.orderTypeDisplayName = nil
    }
}

// Import DesignSystem for consistent styling

struct TicketDetailView: View {
    let location: DailySalesCacheByLocRef
    let selectedDate: Date
    let configuration: BIAPIConfiguration
    let onDismiss: () -> Void
    
    @StateObject private var ticketService: TicketDataService
    @StateObject private var mappingService: OrderTypeMappingService
    @State private var locationSummary: LocationSummary?
    @State private var guestChecks: [GuestCheck] = []
    @State private var isLoading = true
    @State private var error: String?
    @State private var sortColumn: TicketSortColumn = .chkNum
    @State private var sortAscending = false
    @State private var showingExportSheet = false
    @State private var showingHourlyChart = false
    @State private var showingReceiptDetail = false
    @State private var selectedTicket: TicketDetail?
    @State private var dragOffset: CGFloat = 0
    @State private var isCacheUpdating = false
    @State private var isAnimating = false
    @State private var isLoadingChartData = false
    
    init(location: DailySalesCacheByLocRef, selectedDate: Date, configuration: BIAPIConfiguration, tokenService: BIAPITokenService, onDismiss: @escaping () -> Void) {
        self.location = location
        self.selectedDate = selectedDate
        self.configuration = configuration
        self.onDismiss = onDismiss
        
        // Initialize services with shared tokenService
        let supabase = SupabaseConfig.createClient()
        
        self._ticketService = StateObject(wrappedValue: TicketDataService(tokenService: tokenService))
        self._mappingService = StateObject(wrappedValue: OrderTypeMappingService(supabase: supabase))
    }
    
    // Gesture thresholds for swipe back
    private let swipeThreshold: CGFloat = 100
    private let velocityThreshold: CGFloat = 500
    
    // MARK: - Order Type Mapping Helper
    
    /// Get the display name for an order type, using mapping if available
    private func getOrderTypeDisplay(configurationId: UUID, orderTypeNum: Int) async -> String {
        // First, try to get the mapping
        if let mapping = mappingService.mappings.first(where: { 
            $0.configurationId == configurationId && $0.orderTypeNum == orderTypeNum 
        }) {
            return mapping.orderTypeGroup
        }
        
        // If no mapping found, try to get the order type name from the database
        do {
            let response: [OrderType] = try await mappingService.supabase
                .from("order_types")
                .select()
                .eq("configuration_id", value: configurationId.uuidString)
                .eq("order_type_num", value: orderTypeNum)
                .execute()
                .value
            
            if let orderType = response.first {
                return orderType.orderTypeName
            }
        } catch {
            // Silently handle error
        }
        
        // Fallback: return the order type number as string
        return "\(orderTypeNum)"
    }
    
    var body: some View {
        NavigationView {
            ZStack {
                // Background gradient
                LinearGradient(
                    gradient: Gradient(colors: [
                        Color(.systemBackground),
                        Color(.systemGray6)
                    ]),
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()
                
                GeometryReader { geometry in
                    VStack(spacing: 0) {
                        // Header with location info and back button
                        TicketDetailHeader(
                            locationName: location.extractedLocationName,
                            locRef: location.extractedLocRef,
                            selectedDate: selectedDate,
                            onBack: handleDismiss,
                            onExport: { showingExportSheet = true },
                            onChart: {
                                Task {
                                    await MainActor.run {
                                        isLoadingChartData = true
                                    }
                                    await loadChartData()
                                    await MainActor.run {
                                        isLoadingChartData = false
                                        showingHourlyChart = true
                                    }
                                }
                            },
                            onRefresh: forceRefresh,
                            isCacheUpdating: isCacheUpdating,
                            isLoadingChartData: isLoadingChartData
                        )
                        
                        // Main content
                        if isLoading {
                            LoadingTicketView()
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else if let error = error {
                            ErrorTicketView(message: error, onRetry: {
                                Task {
                                    await loadTicketData()
                                }
                            })
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else if let summary = locationSummary {
                            TicketContentView(
                                summary: summary,
                                mappingService: mappingService,
                                sortColumn: $sortColumn,
                                sortAscending: $sortAscending,
                                onTicketTap: { ticket in
                                    selectedTicket = ticket
                                    showingReceiptDetail = true
                                }
                            )
                        } else {
                            EmptyTicketView()
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                }
                .offset(x: dragOffset)
                .animation(DesignSystem.Animation.accessible, value: dragOffset)
            }
        }
        .navigationBarHidden(true)
        .gesture(
            DragGesture()
                .onChanged { value in
                    if !isAnimating && value.translation.width > 0 {
                        dragOffset = min(value.translation.width * 0.3, 50)
                    }
                }
                .onEnded { value in
                    guard !isAnimating else { return }
                    
                    let shouldDismiss = value.translation.width > swipeThreshold || 
                                       value.velocity.width > velocityThreshold
                    
                    if shouldDismiss {
                        handleDismiss()
                    } else {
                        withAnimation(DesignSystem.Animation.standard) {
                            dragOffset = 0
                        }
                    }
                }
        )
        .sheet(isPresented: $showingExportSheet) {
            TicketExportSheet(
                summary: locationSummary,
                isPresented: $showingExportSheet
            )
        }
        .sheet(isPresented: $showingHourlyChart) {
            HourlySalesChartView(
                guestChecks: guestChecks,
                locationName: location.extractedLocationName,
                selectedDate: selectedDate,
                isPresented: $showingHourlyChart,
                totalLocations: 1
            )
        }

        .sheet(item: Binding<TicketDetailItem?>(
            get: { 
                showingReceiptDetail && selectedTicket != nil ? TicketDetailItem(ticket: selectedTicket!) : nil 
            },
            set: { newValue in
                showingReceiptDetail = newValue != nil
                if newValue == nil {
                    selectedTicket = nil
                }
            }
        )) { item in
            ReceiptDetailView(
                ticket: item.ticket,
                location: location,
                selectedDate: selectedDate,
                configuration: configuration,
                tokenService: ticketService.tokenService,
                onDismiss: { 
                    showingReceiptDetail = false
                    selectedTicket = nil
                }
            )
        }

        .onAppear {
            Task {
                await loadTicketData()
            }
        }
    }
    
    // MARK: - Chart Data Loading
    
    private func loadChartData() async {
        print("🔍 [TicketDetailView] Loading chart data for location: \(location.extractedLocationName)")
        
        // Ensure we have guest checks data for the chart
        if guestChecks.isEmpty {
            // If no guest checks, try to load them from cache or API
            await loadTicketData()
        }
        
        // Additional chart-specific data loading can be added here if needed
        print("🔍 [TicketDetailView] Chart data loaded successfully")
    }
    
    private func handleDismiss() {
        isAnimating = true
        withAnimation(DesignSystem.Animation.smooth) {
            onDismiss()
        }
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            isAnimating = false
        }
    }
    
    private func loadTicketData() async {
        print("🔍 [TicketDetailView] Loading ticket data for location: \(location.extractedLocationName) (Ref: \(location.extractedLocRef))")
        isLoading = true
        error = nil
        isCacheUpdating = false
        
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        
        Task {
            // Get configuration from token service
            guard let configuration = await getConfigurationForLocation() else {
                await MainActor.run {
                    error = "Configurazione non trovata"
                    isLoading = false
                }
                return
            }
            
            // Load order type mappings for this configuration
            await mappingService.loadMappings(for: configuration.id)
            
            print("🔍 [TicketDetailView] Calling optimized API for locRef: \(location.extractedLocRef) with feature flags")
            print("🔍 [TicketDetailView] Progressive Pipeline: \(configuration.useProgressivePipeline), Hybrid Cache: \(configuration.useHybridCache)")
            
            // Use the new OPTIMIZED strategy with feature flags support (single location)
            let batchResults: [String: Result<[TicketDetail], Error>]
            if configuration.useProgressivePipeline {
                // Use progressive pipeline for single location (still benefits from parallelization)
                batchResults = await ticketService.progressiveBatchFetchGuestChecks(
                    configuration: configuration,
                    locRefs: [location.extractedLocRef],
                    busDt: selectedDate
                )
            } else {
                // Fall back to progressive V4 batch for single location
                batchResults = await ticketService.progressiveBatchFetchGuestChecks(
                    configuration: configuration,
                    locRefs: [location.extractedLocRef],
                    busDt: selectedDate
                )
            }
            
            // Extract result for our single location
            let result = batchResults[location.extractedLocRef] ?? .failure(NSError(domain: "TicketDetailView", code: 404, userInfo: [NSLocalizedDescriptionKey: "No data found for location"]))
            
            await MainActor.run {
                switch result {
                case .success(let tickets):
                    print("🔍 [TicketDetailView] API call successful, received \(tickets.count) tickets")
                    if tickets.isEmpty {
                        print("🔍 [TicketDetailView] No tickets found for this location")
                        locationSummary = nil
                        guestChecks = []
                    } else {
                        // Create LocationSummary from tickets with configuration ID
                        locationSummary = LocationSummary(
                            from: tickets.map { GuestCheck(
                                guestCheckId: $0.id,    // Use the real guestCheckId
                                chkNum: $0.chkNum,
                                chkTtl: $0.chkTtl,
                                clsdFlag: $0.clsdFlag,
                                clsdLcl: $0.clsdLcl,
                                otNum: $0.otNum,
                                cancelFlag: false,
                                opnBusDt: dateFormatter.string(from: selectedDate),
                                opnLcl: $0.clsdLcl, // Will be improved by getting from cache
                                clsdBusDt: $0.clsdFlag ? dateFormatter.string(from: selectedDate) : nil
                            ) },
                            locationName: location.extractedLocationName,
                            locRef: location.extractedLocRef,
                            configurationId: configuration.id
                        )
                        
                        // For the chart, try to get original GuestCheck data from cache (has correct opnLcl)
                        Task {
                            if let cachedData = await ticketService.cacheService.getGuestChecksFromCache(
                                orgIdentifier: configuration.orgIdentifier,
                                locRef: location.extractedLocRef,
                                busDt: selectedDate,
                                configurationId: configuration.id.uuidString
                            ) {
                                await MainActor.run {
                                    guestChecks = cachedData.guestChecks
                                }
                            } else {
                                await MainActor.run {
                                    let fallbackChecks = locationSummary?.tickets.map { ticket in
                                        GuestCheck(
                                            guestCheckId: ticket.id,    // Use the real guestCheckId
                                            chkNum: ticket.chkNum,
                                            chkTtl: ticket.chkTtl,
                                            clsdFlag: ticket.clsdFlag,
                                            clsdLcl: ticket.clsdLcl,
                                            otNum: ticket.otNum,
                                            cancelFlag: false,
                                            opnBusDt: dateFormatter.string(from: selectedDate),
                                            opnLcl: ticket.clsdLcl,
                                            clsdBusDt: ticket.clsdFlag ? dateFormatter.string(from: selectedDate) : nil
                                        )
                                    } ?? []
                                    guestChecks = fallbackChecks
                                }
                            }
                        }
                    }
                    isLoading = false
                    
                    // Simulate cache updating indicator for 2 seconds after API call
                    isCacheUpdating = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                        isCacheUpdating = false
                    }
                    
                case .failure(let error):
                    print("❌ [TicketDetailView] API call failed: \(error.localizedDescription)")
                    self.error = error.localizedDescription
                    isLoading = false
                }
            }
        }
    }
    
    private func getConfigurationForLocation() async -> BIAPIConfiguration? {
        // Use the configuration passed as parameter instead of creating a new service
        return configuration
    }
    
    /// Forza il refresh dei dati con API call incrementale
    private func forceRefresh() {
        Task {
            await loadTicketData()
        }
    }
}

// MARK: - Header Component

struct TicketDetailHeader: View {
    let locationName: String
    let locRef: String
    let selectedDate: Date
    let onBack: () -> Void
    let onExport: () -> Void
    let onChart: () -> Void
    let onRefresh: () -> Void
    let isCacheUpdating: Bool
    let isLoadingChartData: Bool
    
    private var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.locale = Locale(identifier: "it_IT")
        return formatter.string(from: selectedDate)
    }
    
    var body: some View {
        VStack(spacing: DesignSystem.Spacing.sm) {
            // Navigation and title row
            HStack {
                Button(action: onBack) {
                    HStack(spacing: DesignSystem.Spacing.xs) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: DesignSystem.Layout.iconSize, weight: .medium))
                        Text("Back")
                    }
                    .font(DesignSystem.Typography.headlineSmall)
                    .foregroundColor(.accentColor)
                    .secondaryButtonStyle()
                }
                .buttonStyle(.plain)
                
                Spacer()
                
                // Update button (incremental - doesn't clear cache)
                HStack(spacing: 4) {
                    Button(action: onRefresh) {
                        Image(systemName: "arrow.clockwise.circle")
                            .font(.system(size: DesignSystem.Layout.smallIconSize))
                            .foregroundColor(.green)
                    }
                    .buttonStyle(.plain)
                    
                    // Cache updating indicator
                    if isCacheUpdating {
                        HStack(spacing: 2) {
                            ProgressView()
                                .scaleEffect(0.6)
                                .progressViewStyle(CircularProgressViewStyle(tint: .blue))
                            Text("Cache")
                                .font(.caption2)
                                .foregroundColor(.blue)
                        }
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .background(Color.blue.opacity(0.1))
                        .cornerRadius(4)
                    }
                }
                
                HStack(spacing: 8) {
                    Button(action: onChart) {
                        Group {
                            if isLoadingChartData {
                                ProgressView()
                                    .scaleEffect(0.8)
                                    .progressViewStyle(CircularProgressViewStyle(tint: .orange))
                            } else {
                                HStack(spacing: DesignSystem.Spacing.xs) {
                                    Image(systemName: "chart.line.uptrend.xyaxis")
                                        .font(.system(size: DesignSystem.Layout.smallIconSize))
                                    Text("Chart")
                                }
                            }
                        }
                        .font(DesignSystem.Typography.labelLarge)
                        .foregroundColor(.orange)
                        .secondaryButtonStyle()
                    }
                    .buttonStyle(.plain)
                    .disabled(isLoadingChartData)
                    
                    Button(action: onExport) {
                        HStack(spacing: DesignSystem.Spacing.xs) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: DesignSystem.Layout.smallIconSize))
                            Text("Export")
                        }
                        .font(DesignSystem.Typography.labelLarge)
                        .foregroundColor(.blue)
                        .secondaryButtonStyle()
                    }
                    .buttonStyle(.plain)
                }
            }
            .standardPadding()
            
            // Location title
            VStack(spacing: DesignSystem.Spacing.xs) {
                Text("\(locationName) (\(locRef))")
                    .font(DesignSystem.Typography.displaySmall)
                    .foregroundColor(.primary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                
                Text(formattedDate)
                    .font(DesignSystem.Typography.bodyMedium)
                    .foregroundColor(.blue)
            }
            .standardPadding()
            
            // Divider
            Rectangle()
                .fill(Color(.systemGray5))
                .frame(height: 0.5)
                .opacity(0.6)
        }
        .background(Color(.systemBackground))
    }
}

// MARK: - Content Component

struct TicketContentView: View {
    let summary: LocationSummary
    let mappingService: OrderTypeMappingService
    @Binding var sortColumn: TicketSortColumn
    @Binding var sortAscending: Bool
    let onTicketTap: (TicketDetail) -> Void
    
    @State private var sortedTickets: [TicketDetailWithDisplay] = []
    
    var body: some View {
        VStack(spacing: DesignSystem.Spacing.lg) {
            // KPI Cards
            TicketSummaryCards(summary: summary, sortedTickets: sortedTickets)
                .standardPadding()
            
            // Ticket Table
            VStack(alignment: .leading, spacing: DesignSystem.Spacing.sm) {
                // Table title
                HStack {
                    Text("Dettaglio Ticket")
                        .font(DesignSystem.Typography.headlineLarge)
                        .foregroundColor(.primary)
                    
                    Spacer()
                    
                    Text("\(summary.ticketCount) tickets")
                        .font(DesignSystem.Typography.labelMedium)
                        .foregroundColor(.secondary)
                }
                .standardPadding()
                
                // Table content
                TicketTable(
                    tickets: sortedTickets,
                    sortColumn: $sortColumn,
                    sortAscending: $sortAscending,
                    onSortChanged: applySorting,
                    onTicketTap: onTicketTap
                )
            }
        }
        .onAppear {
            sortedTickets = summary.tickets.map { TicketDetailWithDisplay(ticket: $0) }
            populateOrderTypeDisplayNames()
            applySorting()
        }
        .onChange(of: mappingService.mappings) { oldValue, newValue in
            // Only recalculate if mappings actually changed
            if oldValue.count != newValue.count || 
               !oldValue.elementsEqual(newValue, by: { $0.id == $1.id }) {
                populateOrderTypeDisplayNames()
                applySorting()
            }
        }
        .onChange(of: summary) { oldValue, newValue in
            sortedTickets = newValue.tickets.map { TicketDetailWithDisplay(ticket: $0) }
            populateOrderTypeDisplayNames()
            applySorting()
        }
    }
    
    private func populateOrderTypeDisplayNames() {
        Task {
            // Check if we have any mappings or order types for this configuration
            let hasMappings = !mappingService.mappings.isEmpty
            let hasOrderTypes = await checkIfOrderTypesExist()
            
            // If no mappings and no order types, use simple OT IDs without database queries
            if !hasMappings && !hasOrderTypes {
                await MainActor.run {
                    for i in 0..<sortedTickets.count {
                        sortedTickets[i].orderTypeDisplayName = "OT\(sortedTickets[i].otNum)"
                    }
                }
                return
            }
            
            // Otherwise, populate with proper names
            for i in 0..<sortedTickets.count {
                let ticketWithDisplay = sortedTickets[i]
                if let configurationId = ticketWithDisplay.configurationId {
                    let displayName = await getOrderTypeDisplay(
                        configurationId: configurationId,
                        orderTypeNum: ticketWithDisplay.otNum
                    )
                    
                    await MainActor.run {
                        if i < sortedTickets.count {
                            sortedTickets[i].orderTypeDisplayName = displayName
                        }
                    }
                }
            }
        }
    }
    
    private func checkIfOrderTypesExist() async -> Bool {
        guard let firstTicket = sortedTickets.first,
              let configurationId = firstTicket.configurationId else {
            return false
        }
        
        do {
            let response: [OrderType] = try await mappingService.supabase
                .from("order_types")
                .select("id")
                .eq("configuration_id", value: configurationId.uuidString)
                .limit(1)
                .execute()
                .value
            
            return !response.isEmpty
        } catch {
            return false
        }
    }
    
    private func getOrderTypeDisplay(configurationId: UUID, orderTypeNum: Int) async -> String {
        // First, try to get the mapping
        if let mapping = mappingService.mappings.first(where: { 
            $0.configurationId == configurationId && $0.orderTypeNum == orderTypeNum 
        }) {
            return mapping.orderTypeGroup
        }
        
        // If no mapping found, try to get the order type name from the database
        do {
            let response: [OrderType] = try await mappingService.supabase
                .from("order_types")
                .select()
                .eq("configuration_id", value: configurationId.uuidString)
                .eq("order_type_num", value: orderTypeNum)
                .execute()
                .value
            
            if let orderType = response.first {
                return orderType.orderTypeName
            }
        } catch {
            // Silently handle error
        }
        
        // Fallback: return the order type number as string
        return "OT\(orderTypeNum)"
    }
    
    private func applySorting() {
        switch sortColumn {
        case .chkNum:
            sortedTickets.sort { sortAscending ? $0.chkNum < $1.chkNum : $0.chkNum > $1.chkNum }
        case .clsdFlag:
            sortedTickets.sort { sortAscending ? !$0.clsdFlag && $1.clsdFlag : $0.clsdFlag && !$1.clsdFlag }
        case .clsdLcl:
            sortedTickets.sort { sortAscending ? $0.clsdLcl < $1.clsdLcl : $0.clsdLcl > $1.clsdLcl }
        case .otNum:
            sortedTickets.sort { sortAscending ? 
                ($0.orderTypeDisplayName ?? "\($0.otNum)") < ($1.orderTypeDisplayName ?? "\($1.otNum)") : 
                ($0.orderTypeDisplayName ?? "\($0.otNum)") > ($1.orderTypeDisplayName ?? "\($1.otNum)")
            }
        case .chkTtl:
            sortedTickets.sort { sortAscending ? $0.chkTtl < $1.chkTtl : $0.chkTtl > $1.chkTtl }
        }
    }
}

// MARK: - Summary Cards

struct TicketSummaryCards: View {
    let summary: LocationSummary
    let sortedTickets: [TicketDetailWithDisplay]
    
    var body: some View {
        VStack(spacing: DesignSystem.Spacing.md) {
            // Main KPI row
            HStack(spacing: DesignSystem.Spacing.lg) {
                StatCard(
                    title: "Totale Vendite",
                    value: formatCurrency(summary.totalSales),
                    color: .blue
                )
                
                StatCard(
                    title: "Tickets",
                    value: "\(summary.ticketCount)",
                    color: .orange
                )
            }
            
            // Order Type percentage KPI row
            if !orderTypePercentages.isEmpty {
                HStack(spacing: DesignSystem.Spacing.lg) {
                    ForEach(Array(orderTypePercentages.prefix(3)), id: \.orderType) { percentage in
                        StatCard(
                            title: percentage.orderType,
                            value: String(format: "%.1f%%", percentage.percentage),
                            color: percentage.color
                        )
                    }
                }
            }
        }
        .compactCardStyle()
    }
    
    // Calculate order type percentages
    private var orderTypePercentages: [OrderTypePercentage] {
        guard summary.totalSales > 0 else { return [] }
        
        var orderTypeTotals: [String: Double] = [:]
        
        // Group tickets by order type display name
        for ticket in sortedTickets {
            let orderTypeName = ticket.orderTypeDisplayName ?? "OT\(ticket.otNum)"
            orderTypeTotals[orderTypeName, default: 0] += ticket.chkTtl
        }
        
        // Calculate percentages and sort by percentage (descending)
        let percentages = orderTypeTotals.map { orderType, total in
            let percentage = (total / summary.totalSales) * 100
            return OrderTypePercentage(
                orderType: orderType,
                total: total,
                percentage: percentage,
                color: getColorForOrderType(orderType)
            )
        }.sorted { $0.percentage > $1.percentage }
        
        return percentages
    }
    
    private func getColorForOrderType(_ orderType: String) -> Color {
        let colors: [Color] = [.green, .purple, .red, .indigo, .teal, .pink, .brown, .mint]
        let index = abs(orderType.hashValue) % colors.count
        return colors[index]
    }
    
    private func formatCurrency(_ amount: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = "EUR"
        formatter.maximumFractionDigits = 0
        
        if amount >= 1_000 {
            let kAmount = amount / 1_000
            return String(format: "%.1fK€", kAmount)
        } else {
            return formatter.string(from: NSNumber(value: amount)) ?? "€0"
        }
    }
}

// Helper struct for order type percentages
struct OrderTypePercentage {
    let orderType: String
    let total: Double
    let percentage: Double
    let color: Color
}

struct StatCard: View {
    let title: String
    let value: String
    let color: Color
    
    var body: some View {
        VStack(alignment: .center, spacing: DesignSystem.Spacing.xs) {
            Text(title)
                .font(DesignSystem.Typography.labelMedium)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            
            Text(value)
                .font(DesignSystem.Typography.displaySmall)
                .foregroundColor(color)
                .fontWeight(.bold)
        }
        .frame(maxWidth: .infinity)
        .padding(DesignSystem.Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.medium)
                .fill(color.opacity(0.1))
        )
    }
}

// MARK: - Ticket Table

struct TicketTable: View {
    let tickets: [TicketDetailWithDisplay]
    @Binding var sortColumn: TicketSortColumn
    @Binding var sortAscending: Bool
    let onSortChanged: () -> Void
    let onTicketTap: (TicketDetail) -> Void
    
    var body: some View {
        VStack(spacing: 0) {
            // Table with both horizontal and vertical scroll
            ScrollView([.horizontal, .vertical], showsIndicators: true) {
                VStack(alignment: .leading, spacing: DesignSystem.Spacing.xs) {
                    // Header row
                    HStack(spacing: DesignSystem.Spacing.md) {
                        ForEach(TicketSortColumn.allCases, id: \.self) { column in
                            TicketHeaderButton(
                                column: column,
                                currentSortColumn: sortColumn,
                                sortAscending: sortAscending,
                                onTap: {
                                    if sortColumn == column {
                                        sortAscending.toggle()
                                    } else {
                                        sortColumn = column
                                        sortAscending = true
                                    }
                                    onSortChanged()
                                }
                            )
                        }
                    }
                    .font(DesignSystem.Typography.labelLarge)
                    .foregroundColor(.blue)
                    .padding(.horizontal, DesignSystem.Spacing.md)
                    
                    Divider()
                    
                    // Table rows
                    LazyVStack(spacing: 0) {
                        ForEach(Array(tickets.enumerated()), id: \.element.id) { index, ticket in
                            TicketRow(
                                ticket: ticket,
                                isEven: index % 2 == 0,
                                onTap: { onTicketTap(ticket.ticket) }
                            )
                        }
                    }
                }
                .padding(.bottom, DesignSystem.Spacing.lg)
            }
        }
        .compactCardStyle()
        .standardPadding()
    }
}

struct TicketHeaderButton: View {
    let column: TicketSortColumn
    let currentSortColumn: TicketSortColumn
    let sortAscending: Bool
    let onTap: () -> Void
    
    var body: some View {
        Button(action: onTap) {
            HStack(spacing: DesignSystem.Spacing.xxs) {
                Text(column.displayName)
                    .fontWeight(.semibold)
                
                if currentSortColumn == column {
                    Image(systemName: sortAscending ? "arrow.up" : "arrow.down")
                        .font(.system(size: 10, weight: .semibold))
                }
            }
            .frame(width: column.width, alignment: column.alignment)
        }
        .buttonStyle(.plain)
    }
}

struct TicketRow: View {
    let ticket: TicketDetailWithDisplay
    let isEven: Bool
    let onTap: () -> Void
    
    var body: some View {
        HStack(spacing: DesignSystem.Spacing.md) {
            // Check number - Only tappable element
            Button(action: onTap) {
                Text("\(ticket.chkNum)")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundColor(.accentColor)
                    .underline()
            }
            .buttonStyle(.plain)
            .frame(width: 60, alignment: .leading)
            
            // Status icon - Visual only
            Image(systemName: ticket.statusIcon)
                .foregroundColor(ticket.statusColor == "green" ? .green : .orange)
                .frame(width: 30, alignment: .center)
            
            // Close time - Visual only
            Text(ticket.formattedClsdTime)
                .frame(width: 120, alignment: .leading)
            
            // Order type display name - Visual only
            Text(ticket.orderTypeDisplayName ?? "\(ticket.otNum)")
                .frame(width: 80, alignment: .leading)
                .lineLimit(1)
                .truncationMode(.tail)
            
            // Check total - Visual only
            Text(formatCurrency(ticket.chkTtl))
                .frame(width: 70, alignment: .trailing)
            
            Spacer()
            
            // Tap indicator - Now shows only for the receipt number
            Image(systemName: "info.circle")
                .font(.system(size: 12))
                .foregroundColor(.secondary)
        }
        .font(.system(size: 13.5))
        .foregroundColor(.primary)
        .padding(.horizontal, DesignSystem.Spacing.md)
        .padding(.vertical, DesignSystem.Spacing.xs)
        .background(
            RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.small)
                .fill(isEven ? Color(.systemBackground) : Color(.systemGray6).opacity(0.3))
        )
    }
    
    private func formatCurrency(_ amount: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = "EUR"
        formatter.maximumFractionDigits = 2
        return formatter.string(from: NSNumber(value: amount)) ?? "€0"
    }
}

// MARK: - Loading, Error, and Empty States

struct LoadingTicketView: View {
    var body: some View {
        VStack(spacing: DesignSystem.Spacing.lg) {
            ProgressView()
                .scaleEffect(1.2)
                .tint(.accentColor)
            
            Text("Caricamento dettagli ticket...")
                .font(DesignSystem.Typography.bodyMedium)
                .foregroundColor(.secondary)
        }
    }
}

struct ErrorTicketView: View {
    let message: String
    let onRetry: () -> Void
    
    var body: some View {
        VStack(spacing: DesignSystem.Spacing.lg) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 40))
                .foregroundColor(.orange)
            
            Text("Errore nel caricamento")
                .font(DesignSystem.Typography.headlineLarge)
                .foregroundColor(.primary)
            
            Text(message)
                .font(DesignSystem.Typography.bodyMedium)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, DesignSystem.Spacing.xl)
            
            Button("Riprova", action: onRetry)
                .primaryButtonStyle()
        }
    }
}

struct EmptyTicketView: View {
    var body: some View {
        VStack(spacing: DesignSystem.Spacing.lg) {
            Image(systemName: "doc.text")
                .font(.system(size: 40))
                .foregroundColor(.secondary)
            
            Text("Nessun Ticket")
                .font(DesignSystem.Typography.headlineLarge)
                .foregroundColor(.primary)
            
            Text("Nessun ticket disponibile per questa location e data")
                .font(DesignSystem.Typography.bodyMedium)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
    }
}

// MARK: - Export Sheet

struct TicketExportSheet: View {
    let summary: LocationSummary?
    @Binding var isPresented: Bool
    
    var body: some View {
        NavigationView {
            VStack(spacing: DesignSystem.Spacing.xl) {
                Text("Esporta Ticket")
                    .font(DesignSystem.Typography.displaySmall)
                    .foregroundColor(.primary)
                    .padding(.top, DesignSystem.Spacing.lg)
                
                VStack(spacing: DesignSystem.Spacing.lg) {
                    ExportOptionButton(
                        title: "Esporta CSV",
                        subtitle: "File Excel compatibile",
                        icon: "doc.text",
                        action: { exportCSV() }
                    )
                    
                    ExportOptionButton(
                        title: "Esporta PDF",
                        subtitle: "Documento formattato",
                        icon: "doc.richtext",
                        action: { exportPDF() }
                    )
                    
                    ExportOptionButton(
                        title: "Condividi Riassunto",
                        subtitle: "Statistiche principali",
                        icon: "square.and.arrow.up",
                        action: { shareSummary() }
                    )
                }
                
                Spacer()
            }
            .standardPadding()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Chiudi") {
                        isPresented = false
                    }
                }
            }
        }
    }
    
    private func exportCSV() {
        // Placeholder for CSV export
        print("Export CSV triggered")
        isPresented = false
    }
    
    private func exportPDF() {
        // Placeholder for PDF export
        print("Export PDF triggered")
        isPresented = false
    }
    
    private func shareSummary() {
        // Placeholder for share summary
        print("Share summary triggered")
        isPresented = false
    }
}

struct ExportOptionButton: View {
    let title: String
    let subtitle: String
    let icon: String
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: DesignSystem.Spacing.md) {
                Image(systemName: icon)
                    .font(.system(size: 24))
                    .foregroundColor(.accentColor)
                    .frame(width: 40)
                
                VStack(alignment: .leading, spacing: DesignSystem.Spacing.xxs) {
                    Text(title)
                        .font(DesignSystem.Typography.headlineSmall)
                        .foregroundColor(.primary)
                    
                    Text(subtitle)
                        .font(DesignSystem.Typography.labelMedium)
                        .foregroundColor(.secondary)
                }
                
                Spacer()
                
                Image(systemName: "chevron.right")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
            .padding(DesignSystem.Spacing.md)
            .compactCardStyle()
        }
        .buttonStyle(.plain)
    }
}

