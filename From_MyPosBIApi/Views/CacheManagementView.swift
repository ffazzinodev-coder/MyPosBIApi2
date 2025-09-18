import SwiftUI

struct CacheManagementView: View {
    @ObservedObject var ticketService: TicketDataService
    @ObservedObject var configurationService: BIAPIConfigurationService
    @State private var localCacheSize: String = "Calculating..."
    @State private var localCacheItems: Int = 0
    @State private var showingClearCacheAlert = false
    @State private var isRefreshingCacheInfo = false
    @State private var isSyncingToSupabase = false
    @State private var syncProgress = ""
    @State private var syncTotal = 0
    @State private var syncCompleted = 0
    @State private var isUpdatingFlags = false
    @State private var showingCacheContents = false
    
    init(ticketService: TicketDataService, configurationService: BIAPIConfigurationService) {
        self.ticketService = ticketService
        self.configurationService = configurationService
    }
    
    // MARK: - Computed Properties
    
    private var activeConfiguration: BIAPIConfiguration? {
        configurationService.activeConfiguration
    }
    
    var body: some View {
        Group {
            if let configuration = activeConfiguration {
                cacheManagementContent(for: configuration)
            } else {
                noConfigurationView
            }
        }
        .navigationTitle("Cache Management")
        .navigationBarTitleDisplayMode(.inline)
    }
    
    @ViewBuilder
    private var noConfigurationView: some View {
        VStack(spacing: 20) {
            Image(systemName: "externaldrive.badge.exclamationmark")
                .font(.system(size: 60))
                .foregroundColor(.gray)
            
            Text("No Active Configuration")
                .font(.title2)
                .fontWeight(.medium)
            
            Text("Please configure and activate a BIAPI configuration first in Settings.")
                .font(.body)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
        }
    }
    
    @ViewBuilder
    private func cacheManagementContent(for configuration: BIAPIConfiguration) -> some View {
        Form {
            // Performance Settings (Fixed Optimized)
            Section("Performance Settings") {
                HStack {
                    VStack(alignment: .leading) {
                        Text("Batch Size: \(configuration.batchSize)")
                        Text("Cache Strategy: Hybrid (L1+L2)")
                    }
                    .font(.caption)
                    .foregroundColor(.secondary)
                    Spacer()
                }
            }
            
            // Cache Information
            Section(header: Text("Cache Information")) {
                HStack {
                    Text("Local Cache Size")
                    Spacer()
                    Text(localCacheSize)
                        .foregroundColor(.secondary)
                }
                
                HStack {
                    Text("Local Cache Items")
                    Spacer()
                    Text("\(localCacheItems)")
                        .foregroundColor(.secondary)
                }
                
                Button(action: refreshCacheInfo) {
                    HStack {
                        if isRefreshingCacheInfo {
                            ProgressView()
                                .scaleEffect(0.8)
                        }
                        Text("Refresh Cache Info")
                    }
                }
                .disabled(isRefreshingCacheInfo)
                
                Button("View Cache Contents") {
                    showingCacheContents = true
                }
            }
            
            // Performance Metrics
            Section(header: Text("Performance Metrics")) {
                if let metrics = ticketService.metricsService.getPerformanceComparison() {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Performance Statistics")
                            .font(.headline)
                        
                        HStack {
                            Text("Average Execution Time:")
                            Spacer()
                            Text(String(format: "%.3fs", metrics.avgTime))
                                .foregroundColor(.secondary)
                        }
                        
                        HStack {
                            Text("Total Snapshots:")
                            Spacer()
                            Text("\(metrics.totalSnapshots)")
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            
            // Cache Management Actions
            Section(header: Text("Cache Management"), footer: Text("Cache operations will only affect data for the current configuration: \(configuration.configurationName) (\(configuration.orgIdentifier)). Other configurations' cache data will be preserved.")) {
                Button("Clear Local Cache") {
                    showingClearCacheAlert = true
                }
                .foregroundColor(.orange)
                
                Button(action: {
                    Task {
                        await syncLocalToSupabase()
                    }
                }) {
                    HStack {
                        if isSyncingToSupabase {
                            ProgressView()
                                .scaleEffect(0.8)
                        }
                        Text(isSyncingToSupabase ? "Syncing..." : "Sync Local to Supabase")
                    }
                }
                .disabled(isSyncingToSupabase)
                
                if isSyncingToSupabase && syncTotal > 0 {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Progress:")
                            Spacer()
                            Text("\(syncCompleted) / \(syncTotal)")
                                .monospacedDigit()
                        }
                        .font(.caption)
                        .foregroundColor(.secondary)
                        
                        ProgressView(value: Double(syncCompleted), total: Double(syncTotal))
                            .progressViewStyle(LinearProgressViewStyle())
                        
                        if !syncProgress.isEmpty {
                            Text(syncProgress)
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
        }
        .task {
            await loadCacheInfo(for: configuration)
        }
        .onChange(of: configurationService.activeConfiguration?.id) { _, _ in
            // Refresh cache info when active configuration changes
            Task {
                if let config = activeConfiguration {
                    await loadCacheInfo(for: config)
                }
            }
        }
        .alert("Clear Local Cache?", isPresented: $showingClearCacheAlert) {
            Button("Cancel", role: .cancel) { }
            Button("Clear", role: .destructive) {
                Task {
                    if let config = activeConfiguration {
                        await clearLocalCache(for: config)
                    }
                }
            }
        } message: {
            Text("This will remove all locally cached ticket data. The app will fetch fresh data from Oracle APIs on next access.")
        }
        .sheet(isPresented: $showingCacheContents) {
            if let config = activeConfiguration {
                CacheContentsView(ticketService: ticketService, orgIdentifier: config.orgIdentifier)
            }
        }
    }
    
    // MARK: - Computed Properties
    
    
    // MARK: - Methods
    
    private func loadCacheInfo(for configuration: BIAPIConfiguration) async {
        await MainActor.run {
            isRefreshingCacheInfo = true
        }
        
        // Get cache info only for current configuration's organization
        let size = await ticketService.cacheService.getLocalCacheSize(for: configuration.orgIdentifier)
        let items = await ticketService.cacheService.getLocalCacheItemCount(for: configuration.orgIdentifier)
        
        await MainActor.run {
            localCacheSize = size
            localCacheItems = items
            isRefreshingCacheInfo = false
        }
    }
    
    private func refreshCacheInfo() {
        Task {
            if let config = activeConfiguration {
                await loadCacheInfo(for: config)
            }
        }
    }
    
    private func clearLocalCache(for configuration: BIAPIConfiguration) async {
        // Clear only local cache for current configuration's organization
        await ticketService.cacheService.clearLocalCacheForConfiguration(configuration.orgIdentifier)
        await loadCacheInfo(for: configuration)
        
        print("🗑️ [CACHE_MANAGEMENT] Local cache cleared for org: \(configuration.orgIdentifier)")
    }
    
    private func syncLocalToSupabase() async {
        guard let configuration = activeConfiguration else { return }
        
        await MainActor.run {
            isSyncingToSupabase = true
            syncProgress = "Reading local cache..."
            syncCompleted = 0
            syncTotal = 0
        }
        
        print("🔄 [CACHE_MANAGEMENT] Starting sync from local cache to Supabase for org: \(configuration.orgIdentifier)")
        
        // 1. Read local cache entries only for current configuration's organization
        let entries = await ticketService.cacheService.getLocalCacheEntries(for: configuration.orgIdentifier)
        
        if entries.isEmpty {
            await MainActor.run {
                syncProgress = "ℹ️ No local cache entries found for org: \(configuration.orgIdentifier)"
                isSyncingToSupabase = false
            }
            print("ℹ️ [CACHE_MANAGEMENT] No local cache entries to sync for org: \(configuration.orgIdentifier)")
            return
        }
        
        await MainActor.run {
            syncTotal = entries.count
            syncProgress = "Found \(entries.count) entries to sync for \(configuration.orgIdentifier)"
        }
        
        print("📦 [CACHE_MANAGEMENT] Found \(entries.count) local cache entries to sync for org: \(configuration.orgIdentifier)")
        
        // 3. Upload each entry to Supabase
        var successCount = 0
        var errorCount = 0
        
        for (index, entry) in entries.enumerated() {
            await MainActor.run {
                syncCompleted = index
                syncProgress = "Syncing \(entry.locRef) (\(entry.busDt))..."
            }
            
            do {
                // Parse the business date
                let dateFormatter = DateFormatter()
                dateFormatter.dateFormat = "yyyy-MM-dd"
                
                guard let busDt = dateFormatter.date(from: entry.busDt) else {
                    print("❌ [CACHE_MANAGEMENT] Invalid date format: \(entry.busDt)")
                    errorCount += 1
                    continue
                }
                
                // Use the ticket cache service to save to Supabase
                try await ticketService.cacheService.saveGuestChecks(
                    orgIdentifier: entry.orgIdentifier,
                    locRef: entry.locRef,
                    busDt: busDt,
                    curUTC: entry.curUtc,
                    guestChecks: entry.guestChecks,
                    configurationId: configuration.id.uuidString
                )
                
                successCount += 1
                print("✅ [CACHE_MANAGEMENT] Synced \(entry.locRef) (\(entry.busDt)) - \(entry.guestChecks.count) guest checks")
                
            } catch {
                errorCount += 1
                print("❌ [CACHE_MANAGEMENT] Failed to sync \(entry.locRef) (\(entry.busDt)): \(error.localizedDescription)")
            }
        }
        
        // 4. Final update
        await MainActor.run {
            syncCompleted = entries.count
            let finalMessage = "✅ Sync complete: \(successCount) success, \(errorCount) failed"
            syncProgress = finalMessage
            
            // Clear progress after 3 seconds
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                self.isSyncingToSupabase = false
                self.syncProgress = ""
                self.syncTotal = 0
                self.syncCompleted = 0
            }
        }
        
        print("🔄 [CACHE_MANAGEMENT] ✅ Sync completed: \(successCount) success, \(errorCount) failed")
    }
    
}

struct PerformanceMetricsDetailView: View {
    @ObservedObject var metricsService: PerformanceMetricsService
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let metrics = metricsService.currentMetrics {
                        MetricsCardView(title: "Execution Time", value: String(format: "%.3fs", metrics.averageExecutionTime), icon: "timer")
                        
                        MetricsCardView(title: "P95 Execution", value: String(format: "%.3fs", metrics.p95ExecutionTime), icon: "chart.line.uptrend.xyaxis")
                        
                        MetricsCardView(title: "Cache Hit Rate", value: String(format: "%.1f%%", metrics.hybridCacheHitRate * 100), icon: "externaldrive")
                        
                        MetricsCardView(title: "API Error Rate", value: String(format: "%.1f%%", metrics.apiErrorRate * 100), icon: "exclamationmark.triangle")
                        
                        MetricsCardView(title: "Memory Usage", value: ByteCountFormatter.string(fromByteCount: Int64(metrics.memoryUsage), countStyle: .memory), icon: "memorychip")
                    } else {
                        Text("No performance metrics available")
                            .foregroundColor(.secondary)
                            .padding()
                    }
                    
                    // Performance History
                    if !metricsService.snapshots.isEmpty {
                        VStack(alignment: .leading) {
                            Text("Recent Performance History")
                                .font(.headline)
                                .padding(.horizontal)
                            
                            ForEach(Array(metricsService.snapshots.suffix(10).enumerated()), id: \.offset) { index, snapshot in
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text(snapshot.pipelineType.rawValue)
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                        Text("\(snapshot.locationsProcessed) locations")
                                            .font(.caption2)
                                    }
                                    
                                    Spacer()
                                    
                                    Text(String(format: "%.3fs", snapshot.executionTime))
                                        .fontWeight(.medium)
                                    
                                    Text(String(format: "%.1f%%", Double(snapshot.successfulLocations) / Double(snapshot.locationsProcessed) * 100))
                                        .foregroundColor(.green)
                                        .font(.caption)
                                }
                                .padding(.horizontal)
                                .padding(.vertical, 4)
                            }
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("Performance Metrics")
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarItems(trailing: Button("Done") { dismiss() })
        }
    }
}

struct CacheContentsView: View {
    @ObservedObject var ticketService: TicketDataService
    let orgIdentifier: String // Add organization identifier for filtering
    @Environment(\.dismiss) private var dismiss
    @State private var cacheEntries: [GuestChecksCacheEntry] = []
    @State private var isLoading = true
    @State private var selectedEntry: GuestChecksCacheEntry?
    @State private var expandedGroups: Set<String> = [] // Track which groups are expanded
    
    // MARK: - Computed Properties
    
    /// Group cache entries by date, then by type (Guest Checks vs Sales Summary)
    private var groupedCacheEntries: [String: [String: [GuestChecksCacheEntry]]] {
        var dateGroups: [String: [String: [GuestChecksCacheEntry]]] = [:]
        
        for entry in cacheEntries {
            let dateKey = "📅 \(entry.busDt)"
            let typeKey = entry.locRef == "SALES_SUMMARY" ? "📊 Sales Summary" : "🎫 Guest Checks"
            
            if dateGroups[dateKey] == nil {
                dateGroups[dateKey] = [:]
            }
            if dateGroups[dateKey]?[typeKey] == nil {
                dateGroups[dateKey]?[typeKey] = []
            }
            dateGroups[dateKey]?[typeKey]?.append(entry)
        }
        
        // Sort entries within each type group by locRef alphabetically
        for dateKey in dateGroups.keys {
            for typeKey in dateGroups[dateKey]!.keys {
                dateGroups[dateKey]?[typeKey]?.sort { $0.locRef < $1.locRef }
            }
        }
        
        // Sort date groups by date (newest first)
        let sortedDateGroups = dateGroups.sorted { group1, group2 in
            let date1 = group1.key.replacingOccurrences(of: "📅 ", with: "")
            let date2 = group2.key.replacingOccurrences(of: "📅 ", with: "")
            return date1 > date2
        }
        
        return Dictionary(uniqueKeysWithValues: sortedDateGroups)
    }
    
    /// Determine group name based on locRef for guest checks
    private func getMacroArea(for locRef: String) -> String {
        // Special case for sales summary
        if locRef == "SALES_SUMMARY" {
            return "📊 Sales Summary"
        }
        
        // For guest checks, group by location type or use the locRef directly
        // All guest checks should be under "Guest Checks" unless they're sales summary
        return "🎫 Guest Checks"
    }
    
    var body: some View {
        NavigationView {
            Group {
                if isLoading {
                    VStack {
                        ProgressView("Loading cache contents...")
                            .padding()
                    }
                } else if cacheEntries.isEmpty {
                    VStack(spacing: 20) {
                        Image(systemName: "externaldrive.badge.xmark")
                            .font(.system(size: 60))
                            .foregroundColor(.gray)
                        
                        Text("No Cache Entries")
                            .font(.title2)
                            .fontWeight(.medium)
                        
                        Text("Local cache is empty. Use the progressive pipeline to populate the cache.")
                            .font(.body)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                    }
                } else {
                    List {
                        Section(header: Text("Local Cache Entries for \(orgIdentifier) (\(cacheEntries.count))")) {
                            ForEach(groupedCacheEntries.keys.sorted(), id: \.self) { dateKey in
                                let dateGroups = groupedCacheEntries[dateKey] ?? [:]
                                let totalEntries = dateGroups.values.flatMap { $0 }.count
                                let isDateExpanded = expandedGroups.contains(dateKey)
                                
                                DisclosureGroup(
                                    isExpanded: Binding(
                                        get: { isDateExpanded },
                                        set: { newValue in
                                            if newValue {
                                                expandedGroups.insert(dateKey)
                                            } else {
                                                expandedGroups.remove(dateKey)
                                            }
                                        }
                                    )
                                ) {
                                    // Show type groups within each date
                                    ForEach(dateGroups.keys.sorted(), id: \.self) { typeKey in
                                        let typeEntries = dateGroups[typeKey] ?? []
                                        let typeGroupKey = "\(dateKey)-\(typeKey)"
                                        let isTypeExpanded = expandedGroups.contains(typeGroupKey)
                                        
                                        DisclosureGroup(
                                            isExpanded: Binding(
                                                get: { isTypeExpanded },
                                                set: { newValue in
                                                    if newValue {
                                                        expandedGroups.insert(typeGroupKey)
                                                    } else {
                                                        expandedGroups.remove(typeGroupKey)
                                                    }
                                                }
                                            )
                                        ) {
                                            ForEach(typeEntries, id: \.id) { entry in
                                                CacheEntryRow(entry: entry) {
                                                    selectedEntry = entry
                                                }
                                            }
                                        } label: {
                                            HStack {
                                                Image(systemName: typeKey.contains("Sales") ? "chart.bar" : "ticket")
                                                    .foregroundColor(typeKey.contains("Sales") ? .green : .blue)
                                                Text(typeKey)
                                                    .font(.subheadline)
                                                    .foregroundColor(.primary)
                                                
                                                Spacer()
                                                
                                                Text("\(typeEntries.count)")
                                                    .font(.caption)
                                                    .foregroundColor(.white)
                                                    .padding(.horizontal, 8)
                                                    .padding(.vertical, 4)
                                                    .background(typeKey.contains("Sales") ? Color.green : Color.blue)
                                                    .cornerRadius(12)
                                            }
                                        }
                                    }
                                } label: {
                                    HStack {
                                        Image(systemName: "calendar")
                                            .foregroundColor(.blue)
                                        Text(dateKey)
                                            .font(.headline)
                                            .foregroundColor(.primary)
                                        
                                        Spacer()
                                        
                                        Text("\(totalEntries)")
                                            .font(.caption)
                                            .foregroundColor(.white)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(Color.blue)
                                            .cornerRadius(12)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Cache Contents")
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarItems(
                leading: Button(expandedGroups.count == getAllPossibleGroups().count ? "Collapse All" : "Expand All") {
                    if expandedGroups.count == getAllPossibleGroups().count {
                        // Collapse all
                        expandedGroups.removeAll()
                    } else {
                        // Expand all
                        expandedGroups = getAllPossibleGroups()
                    }
                },
                trailing: Button("Done") { dismiss() }
            )
            .task {
                await loadCacheContents()
            }
        }
        .sheet(item: $selectedEntry) { entry in
            CacheEntryDetailView(entry: entry)
        }
    }
    
    private func getAllPossibleGroups() -> Set<String> {
        var allGroups: Set<String> = []
        
        for dateKey in groupedCacheEntries.keys {
            allGroups.insert(dateKey)
            
            let dateGroups = groupedCacheEntries[dateKey] ?? [:]
            for typeKey in dateGroups.keys {
                allGroups.insert("\(dateKey)-\(typeKey)")
            }
        }
        
        return allGroups
    }
    
    private func loadCacheContents() async {
        // Load cache entries only for the specified organization
        let entries = await ticketService.cacheService.getLocalCacheEntries(for: orgIdentifier)
        
        await MainActor.run {
            cacheEntries = entries.sorted { $0.updatedAt > $1.updatedAt }
            isLoading = false
            
            // Auto-expand ALL groups by default for better user experience
            // This shows the complete hierarchical structure immediately
            let dateGroups = Dictionary(grouping: cacheEntries) { "📅 \($0.busDt)" }
            let sortedDateKeys = dateGroups.keys.sorted { date1, date2 in
                let d1 = date1.replacingOccurrences(of: "📅 ", with: "")
                let d2 = date2.replacingOccurrences(of: "📅 ", with: "")
                return d1 > d2 // Date descending (most recent first)
            }
            
            // Expand ALL date groups and their type groups
            var groupsToExpand: Set<String> = Set(sortedDateKeys)
            
            // Also expand ALL type groups within ALL dates
            for dateKey in sortedDateKeys {
                let entriesForDate = dateGroups[dateKey] ?? []
                let hasSalesSummary = entriesForDate.contains { $0.locRef == "SALES_SUMMARY" }
                let hasGuestChecks = entriesForDate.contains { $0.locRef != "SALES_SUMMARY" }
                
                if hasSalesSummary {
                    groupsToExpand.insert("\(dateKey)-📊 Sales Summary")
                }
                if hasGuestChecks {
                    groupsToExpand.insert("\(dateKey)-🎫 Guest Checks")
                }
            }
            
            expandedGroups = groupsToExpand
        }
    }
}

struct CacheEntryRow: View {
    let entry: GuestChecksCacheEntry
    let onTap: () -> Void
    
    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(entry.locRef)
                        .font(.headline)
                        .foregroundColor(.primary)
                    
                    Spacer()
                    
                    Text("\(entry.guestChecks.count)")
                        .font(.caption)
                        .foregroundColor(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.blue)
                        .cornerRadius(4)
                }
                
                Text("Date: \(entry.busDt)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                Text("Org: \(entry.orgIdentifier)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                Text("Updated: \(formattedDate(entry.updatedAt))")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            .padding(.vertical, 2)
        }
        .buttonStyle(PlainButtonStyle())
    }
    
    private func formattedDate(_ dateString: String) -> String {
        let inputFormatter = DateFormatter()
        inputFormatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss+00:00"
        
        let outputFormatter = DateFormatter()
        outputFormatter.dateStyle = .short
        outputFormatter.timeStyle = .short
        
        if let date = inputFormatter.date(from: dateString) {
            return outputFormatter.string(from: date)
        }
        return dateString
    }
}

struct CacheEntryDetailView: View {
    let entry: GuestChecksCacheEntry
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Header Info
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Cache Entry Details")
                            .font(.title2)
                            .fontWeight(.bold)
                        
                        CacheInfoRow(label: "Location", value: entry.locRef)
                        CacheInfoRow(label: "Organization", value: entry.orgIdentifier)
                        CacheInfoRow(label: "Business Date", value: entry.busDt)
                        CacheInfoRow(label: "Last Updated", value: formattedDate(entry.updatedAt))
                        CacheInfoRow(label: "curUTC", value: entry.curUtc)
                        CacheInfoRow(label: "Guest Checks Count", value: "\(entry.guestChecks.count)")
                    }
                    .padding()
                    .background(Color(.systemGray6))
                    .cornerRadius(12)
                    
                    // Guest Checks
                    if !entry.guestChecks.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Guest Checks (\(entry.guestChecks.count))")
                                .font(.headline)
                            
                            LazyVStack(spacing: 8) {
                                ForEach(Array(entry.guestChecks.enumerated()), id: \.offset) { index, guestCheck in
                                    GuestCheckRow(guestCheck: guestCheck, index: index + 1)
                                }
                            }
                        }
                    } else {
                        VStack {
                            Image(systemName: "doc.badge.plus")
                                .font(.system(size: 50))
                                .foregroundColor(.gray)
                            Text("No Guest Checks")
                                .font(.headline)
                                .foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 100)
                        .background(Color(.systemGray6))
                        .cornerRadius(12)
                    }
                }
                .padding()
            }
            .navigationTitle("Cache Entry")
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarItems(trailing: Button("Done") { dismiss() })
        }
    }
    
    private func formattedDate(_ dateString: String) -> String {
        let inputFormatter = DateFormatter()
        inputFormatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss+00:00"
        
        let outputFormatter = DateFormatter()
        outputFormatter.dateStyle = .medium
        outputFormatter.timeStyle = .short
        
        if let date = inputFormatter.date(from: dateString) {
            return outputFormatter.string(from: date)
        }
        return dateString
    }
}

struct CacheInfoRow: View {
    let label: String
    let value: String
    
    var body: some View {
        HStack {
            Text(label + ":")
                .fontWeight(.medium)
            Spacer()
            Text(value)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.trailing)
        }
    }
}

struct GuestCheckRow: View {
    let guestCheck: GuestCheck
    let index: Int
    
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("#\(index)")
                    .font(.caption)
                    .fontWeight(.bold)
                    .foregroundColor(.blue)
                
                Text("ID: \(guestCheck.guestCheckId)")
                    .font(.caption)
                    .fontWeight(.medium)
                
                Spacer()
                
                Text("€\(String(format: "%.2f", guestCheck.chkTtl))")
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundColor(.green)
            }
            
            HStack {
                Text("Check #\(guestCheck.chkNum)")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                
                Spacer()
                
                Text("OT: \(guestCheck.otNum)")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                
                if guestCheck.cancelFlag {
                    Text("CANCELLED")
                        .font(.caption2)
                        .foregroundColor(.red)
                        .fontWeight(.bold)
                }
            }
            
            if let closeTime = guestCheck.clsdLcl {
                Text("Open: \(formattedTime(guestCheck.opnLcl)) | Close: \(formattedTime(closeTime))")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
        .padding(8)
        .background(Color(.systemBackground))
        .cornerRadius(6)
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(Color(.systemGray4), lineWidth: 0.5)
        )
    }
    
    private func formattedTime(_ dateString: String) -> String {
        let inputFormatter = DateFormatter()
        inputFormatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        
        let outputFormatter = DateFormatter()
        outputFormatter.timeStyle = .short
        
        if let date = inputFormatter.date(from: dateString) {
            return outputFormatter.string(from: date)
        }
        return String(dateString.suffix(8))
    }
}

struct MetricsCardView: View {
    let title: String
    let value: String
    let icon: String
    
    var body: some View {
        HStack {
            Image(systemName: icon)
                .foregroundColor(.blue)
                .frame(width: 24)
            
            VStack(alignment: .leading) {
                Text(title)
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text(value)
                    .font(.title3)
                    .fontWeight(.medium)
            }
            
            Spacer()
        }
        .padding()
        .background(Color(.systemGray6))
        .cornerRadius(8)
    }
}
