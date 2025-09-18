import SwiftUI
import UIKit
import Charts
#if canImport(Supabase)
import Supabase
#endif

struct HomeView: View {
    var onSignOut: () -> Void

    @State private var revenue: Double = 0
    @State private var orders: Int = 0
    @State private var selectedDate: Date = Date()
    @State private var topLocations: [TopLocation] = []
    @State private var isLoading: Bool = false
    @State private var loadError: String?
    @State private var searchText: String = ""
    @State private var weeklyAll: [DailyPoint] = []
    @State private var weeklyByLoc: [String: [DailyPoint]] = [:]
    @State private var hourlyPoints: [TicketService.HourlyPoint] = []
    @State private var locationCount: Int = 0            // total locations for day
    @State private var locationNonZeroCount: Int = 0     // locations with orders > 0
    @State private var selectedLocCode: String? = nil
    @State private var userId: UUID? = nil
    @State private var configurations: [BiapiConfiguration] = []
    @State private var selectedConfiguration: BiapiConfiguration? = nil
    @State private var showConfigPicker: Bool = false
    @State private var isLoadingConfigs: Bool = false
    @State private var noConfigs: Bool = false
    @State private var isRefreshing: Bool = false
    @State private var isPreloading: Bool = false
    @State private var refreshDone: Int = 0
    @State private var refreshTotal: Int = 0
    @State private var isWritingDB: Bool = false
    @State private var dbChunkLabel: String? = nil
    // Transient in-memory live data during refresh (not persisted on device)
    @State private var liveByLoc: [String:(name: String, revenue: Double, orders: Int)] = [:]
    @State private var uiUpdatedEarly: Bool = false // Flag to track if UI was updated before DB write
    // Track current reload task to avoid overlapping updates
    @State private var reloadTask: Task<Void, Never>? = nil
    // Navigation path for programmatic navigation
    @State private var navigationPath = NavigationPath()
    // Sheet state for full screen views
    @State private var showingSalesByLocation = false
    @State private var showingMemoryExplorer = false
    // Device Memory Flag
    @State private var useDeviceMemoryOnly: Bool = false
    // Navigation
    private     enum Route: Hashable {
        case locations
        case tickets(code: String, name: String)
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            ScrollView {
                VStack(spacing: 20) {
                    // Config selector / indicator
                    if let config = selectedConfiguration {
                        VStack(spacing: 8) {
                            HStack(spacing: 10) {
                                Button {
                                    Task { await presentConfigurationPicker() }
                                } label: {
                                    Image(systemName: "gearshape.fill")
                                        .foregroundColor(.secondary)
                                }
                                .disabled(isRefreshing)
                                
                                // Compact configuration info - just org identifier
                                Text(config.org_identifier)
                                    .font(.subheadline.weight(.semibold))
                                    .textCase(.uppercase)
                                    .monospaced()
                                
                                Spacer()
                                
                                // Device Memory Toggle
                                Image(systemName: useDeviceMemoryOnly ? "memorychip.fill" : "memorychip")
                                    .foregroundColor(useDeviceMemoryOnly ? .blue : .secondary)
                                    .onTapGesture {
                                        toggleDeviceMemoryFlag()
                                    }
                                    .onLongPressGesture {
                                        // Long tap: apri Memory Explorer
                                        if let config = selectedConfiguration, let uid = userId {
                                            showingMemoryExplorer = true
                                        }
                                    }
                                    .disabled(isRefreshing)
                                
                                Button {
                                    Task { await manualRefresh() }
                                } label: {
                                    Image(systemName: "arrow.clockwise.circle")
                                }
                                .disabled(isLoading || isRefreshing)
                            }
                            
                            // Progress indicators below the main line
                            if isRefreshing {
                                    VStack(alignment: .leading, spacing: 6) {
                                        if isWritingDB {
                                            // When DB write is in progress show linear progress and chunk label if available
                                            if refreshTotal > 0 {
                                                VStack(alignment: .leading, spacing: 6) {
                                                    ProgressView(value: refreshTotal > 0 ? Double(refreshDone) / Double(refreshTotal) : 0)
                                                        .progressViewStyle(.linear)
                                                        .tint(.accentColor)
                                                    HStack(spacing: 8) {
                                                        Text("Scrittura DB")
                                                            .font(.caption2)
                                                            .foregroundColor(.secondary)
                                                        if let lbl = dbChunkLabel { Text(lbl).font(.caption2).foregroundColor(.secondary).monospaced() }
                                                        Spacer()
                                                        Text("\(refreshDone)/\(refreshTotal)")
                                                            .font(.caption2)
                                                            .foregroundColor(.secondary)
                                                            .monospaced()
                                                    }
                                                }
                                            } else {
                                                HStack(spacing: 8) {
                                                    ProgressView().scaleEffect(0.8)
                                                    Text("Writing to database…")
                                                        .font(.caption2)
                                                        .foregroundColor(.secondary)
                                                }
                                            }
                            } else if isPreloading || refreshDone == 0 {
                                HStack(spacing: 8) {
                                    ProgressView().scaleEffect(0.8)
                                    if refreshTotal > 0 {
                                        Text("Preparazione (0/\(refreshTotal))…")
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                    } else {
                                        Text("Preparazione…")
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                    }
                                }
                            } else if let lbl = dbChunkLabel, !lbl.isEmpty && !isWritingDB {
                                // Show processing messages (not DB write)
                                HStack(spacing: 8) {
                                    ProgressView().scaleEffect(0.8)
                                    Text(lbl)
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                }
                            } else {
                                            ProgressView(value: refreshTotal > 0 ? Double(refreshDone) / Double(refreshTotal) : 0)
                                                .progressViewStyle(.linear)
                                                .tint(.accentColor)
                                            Text("Aggiornamento: \(refreshDone)/\(refreshTotal) • Rimasti: \(max(refreshTotal - refreshDone, 0))")
                                                .font(.caption2)
                                                .foregroundColor(.secondary)
                                        }
                                    }
                                    .transition(.opacity)
                            }
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.secondary.opacity(0.08)))
                    } else {
                        if isLoadingConfigs {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("Caricamento configurazioni…")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            .padding(.top, 8)
                        } else if noConfigs {
                            HStack(spacing: 10) {
                                Image(systemName: "gearshape")
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Nessuna configurazione disponibile")
                                        .font(.subheadline.weight(.semibold))
                                    Text("Aggiungi o assegnane una dal backend, poi aggiorna.")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                Button("Riprova") { Task { await ensureConfigurationAndLoad() } }
                                    .font(.caption.weight(.semibold))
                            }
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.secondary.opacity(0.08)))
                        }
                    }

                    DateControlsView(date: $selectedDate, isWritingDB: isWritingDB)
                    KPIGrid(
                        revenue: displayedRevenue,
                        orders: displayedOrders,
                        averageCheck: displayedOrders > 0 ? displayedRevenue / Double(displayedOrders) : 0,
                        locationCount: locationCount,
                        locationNonZeroCount: locationNonZeroCount
                    )

                    if !filteredLocations.isEmpty {
                        Button(action: {
                            showingSalesByLocation = true
                        }) {
                            HStack {
                                Text("Top Location").font(.headline)
                                Spacer()
                                Image(systemName: "chevron.right").foregroundColor(.secondary)
                            }
                            .padding(.top, 8)
                        }
                        .buttonStyle(PlainButtonStyle())
                        let rowHeight: CGFloat = 50
                        let visibleRows = min(filteredLocations.count, 3)
                        ScrollView(.vertical, showsIndicators: true) {
                            LazyVStack(spacing: 0) {
                                ForEach(Array(filteredLocations.enumerated()), id: \.1.code) { index, loc in
                                    HStack(alignment: .firstTextBaseline) {
                                        Image(systemName: "mappin.and.ellipse").foregroundColor(.indigo)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(loc.name).font(.body.weight(.semibold))
                                            Text(loc.code)
                                                .font(.caption2)
                                                .foregroundColor(.secondary)
                                                .textCase(.uppercase)
                                                .monospaced()
                                        }
                                        Spacer()
                                        Text(loc.revenue.formatted(.currency(code: "EUR").precision(.fractionLength(0))))
                                            .font(.callout.weight(.semibold))
                                            .monospacedDigit()
                                    }
                                    .padding(.vertical, 6)
                                    .padding(.horizontal, 6)
                                    .contentShape(Rectangle())
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(selectedLocCode == loc.code ? Color.accentColor.opacity(0.08) : Color.clear)
                                    )
                                    .onTapGesture {
                                        if selectedLocCode == loc.code { selectedLocCode = nil } else { selectedLocCode = loc.code }
                                    }
                                    .onLongPressGesture {
                                        // Haptic feedback
                                        let impactFeedback = UIImpactFeedbackGenerator(style: .medium)
                                        impactFeedback.impactOccurred()
                                        // Long tap: navigate directly to tickets
                                        navigationPath.append(Route.tickets(code: loc.code, name: loc.name))
                                    }
                                    if index < filteredLocations.count - 1 {
                                        Divider().padding(.leading, 26)
                                    }
                                }
                            }
                        }
                        .frame(height: CGFloat(visibleRows) * rowHeight)
                        .padding(.vertical, 2)
                    }

                    HStack {
                        SectionHeader(title: "Week Sales")
                        Spacer()
                        if let code = selectedLocCode {
                            let label = topLocations.first(where: { $0.code == code })?.name ?? code
                            Text(label)
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(Color.secondary.opacity(0.15)))
                                .overlay(Capsule().stroke(Color.primary.opacity(0.06), lineWidth: 1))
                                .onTapGesture { selectedLocCode = nil }
                        }
                    }
                    WeeklyTrendCard(points: trendPoints)
                        .frame(height: 180)
                        .padding()
                        .onTapGesture { if selectedLocCode != nil { selectedLocCode = nil } }
                    if isLoading { ProgressView().padding(.top, 4) }
                    if let loadError { Text(loadError).foregroundColor(.red).font(.footnote) }

                    // Hourly Sales section
                    HStack {
                        SectionHeader(title: "Hourly Sales")
                        Spacer()
                    }
                    HourlySalesCard(points: hourlyPoints)
                        .frame(height: 180)
                        .padding(.top, 4)
                }
                .padding()
            }
            .refreshable {
                // Avoid overlapping loads that SwiftUI may cancel
                // Also block during DB write phase
                if !isLoading && !isRefreshing && !isWritingDB {
                    reloadTask?.cancel()
                    reloadTask = Task { await reloadData() }
                    // Await the task to keep pull-to-refresh spinner consistent
                    await reloadTask?.value
                }
            }
            .navigationTitle("Dashboard")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .locations:
                    if let config = selectedConfiguration {
                        LocationsView(configurationId: config.id, date: selectedDate, userId: userId!, initialLocations: topLocations)
                    } else {
                        Text("Seleziona una configurazione")
                    }
                case .tickets(let code, let name):
                    if let config = selectedConfiguration {
                        LocationTicketsView(configurationId: config.id, date: selectedDate, locRef: code, locationName: name)
                    } else {
                        Text("Seleziona una configurazione")
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    HStack(spacing: 8) {
                        UserAvatarView(url: userAvatarURL, initials: userInitials)
                        Button(action: onSignOut) {
                            Image(systemName: "rectangle.portrait.and.arrow.right")
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .task { await ensureConfigurationAndLoad() }
            .onChange(of: selectedDate) { _, _ in
                // Cancel any in-flight reload to prevent race conditions
                reloadTask?.cancel()
                reloadTask = Task { await reloadData() }
            }
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Cerca location o codice")
            .sheet(isPresented: $showConfigPicker) { configurationPicker }
            .fullScreenCover(isPresented: $showingSalesByLocation) {
                if let config = selectedConfiguration {
                    SalesByLocationView(
                        selectedDate: selectedDate,
                        configurationId: config.id,
                        configurationName: config.configuration_name,
                        orgIdentifier: config.org_identifier,
                        locationData: topLocations.map { loc in
                            LocationSalesData(
                                locRef: loc.code,
                                name: loc.name,
                                revenue: loc.revenue,
                                orders: loc.orders
                            )
                        },
                        totalRevenue: revenue,
                        totalOrders: orders,
                        locationCount: locationCount
                    )
                }
            }
            .sheet(isPresented: $showingMemoryExplorer) {
                if let config = selectedConfiguration, let uid = userId {
                    MemoryExplorerView(
                        configurationId: config.id,
                        userId: uid
                    )
                }
            }
            .onChange(of: selectedLocCode) { _, newCode in
                // Refetch hourly when location filter changes (keep other widgets reactive without reload)
                guard let configId = selectedConfiguration?.id else { return }
                Task { @MainActor in
                    do {
                        let hp = try await TicketService.shared.fetchHourlySales(date: selectedDate, configurationId: configId, locRef: newCode)
                        hourlyPoints = hp
                    } catch {
                        #if DEBUG
                        print("[Home] Hourly refetch failed: \(error.localizedDescription)")
                        #endif
                    }
                }
            }
        }
    }
}

// MARK: - Date Controls
private struct DateControlsView: View {
    @Binding var date: Date
    let isWritingDB: Bool
    @State private var showPicker: Bool = false
    @State private var draftDate: Date = Date()

    var body: some View {
        HStack(spacing: 10) {
            CircleIconButton(systemName: "chevron.left", size: 28) { shiftDate(by: -1) }
                .disabled(isWritingDB)

            Button {
                draftDate = date
                showPicker.toggle()
            } label: {
                Text(compact(date))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundColor(.primary)
            }
            .disabled(isWritingDB)
            .sheet(isPresented: $showPicker) {
                NavigationStack {
                    VStack {
                        DatePicker("", selection: $draftDate, displayedComponents: .date)
                            .datePickerStyle(.graphical)
                            .labelsHidden()
                            .padding()
                        Spacer(minLength: 0)
                    }
                    .navigationTitle("Seleziona data")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Annulla") { showPicker = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("OK") {
                                date = draftDate
                                showPicker = false
                            }
                            .bold()
                        }
                    }
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }

            CircleIconButton(systemName: "chevron.right", size: 28) { shiftDate(by: 1) }
                .disabled(Calendar.current.isDateInToday(date) || isWritingDB)

            Spacer(minLength: 8)

            QuickButton(title: "Today", isActive: Calendar.current.isDateInToday(date), disabled: isWritingDB) { date = Date() }
            QuickButton(title: "Yesterday", isActive: Calendar.current.isDateInYesterday(date), disabled: isWritingDB) { date = Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? date }
        }
    }

    private func shiftDate(by days: Int) {
        if let newDate = Calendar.current.date(byAdding: .day, value: days, to: date) {
            date = newDate
        }
    }

    private func compact(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "it_IT")
        fmt.dateFormat = "dd MMM yyyy" // es: 16 set 2025
        return fmt.string(from: date)
    }
}

private struct CircleIconButton: View {
    let systemName: String
    var size: CGFloat = 34
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.subheadline.weight(.semibold))
                .frame(width: size, height: size)
                .background(Color.secondary.opacity(0.12))
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
    }
}

private struct QuickButton: View {
    let title: String
    var isActive: Bool = false
    var disabled: Bool = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(minWidth: 56)
                .background(
                    Capsule(style: .circular)
                        .fill(isActive ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.12))
                )
                .overlay(
                    Capsule(style: .circular)
                        .stroke(isActive ? Color.accentColor : Color.clear, lineWidth: 1)
                )
                .foregroundColor(disabled ? Color.secondary : (isActive ? Color.accentColor : Color.primary))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }
}

private struct KPIGrid: View {
    let revenue: Double
    let orders: Int
    let averageCheck: Double
    let locationCount: Int
    let locationNonZeroCount: Int

    var body: some View {
        // Adaptive per migliore leggibilità e allineamento su vari dispositivi
        let columns = [GridItem(.adaptive(minimum: 130), spacing: 12, alignment: .top)]
        LazyVGrid(columns: columns, spacing: 12) {
            KPI(title: "Revenue", value: revenue.formatted(.currency(code: "EUR")), icon: "eurosign.circle.fill", color: .green)
            KPI(title: "order", value: orders.formatted(.number.grouping(.automatic)), icon: "cart.fill", color: .blue)
            KPI(title: "Average check", value: averageCheck.formatted(.currency(code: "EUR")), icon: "banknote.fill", color: .purple)
            KPI(title: "Locations", value: locationNonZeroCount.formatted(.number.grouping(.automatic)), icon: "testtube.2", color: .orange)
        }
    }

}

private struct TrailingPercent: Identifiable { let id = UUID(); let label: String; let value: Double }

private struct KPI: View {
    let title: String
    let value: String
    let icon: String
    let color: Color
    var trailingPercents: [TrailingPercent] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(color.opacity(0.15))
                    Image(systemName: icon)
                        .foregroundColor(color)
                }
                .frame(width: 28, height: 28)
                Spacer()
            }
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)
            Text(value)
                .font(.title3.weight(.semibold))
                .fontDesign(.rounded)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(14)
        .frame(minHeight: 110, maxHeight: 110, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(.thinMaterial))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
        .overlay(alignment: .topTrailing) {
            if !trailingPercents.isEmpty {
                VStack(alignment: .trailing, spacing: 4) {
                    ForEach(trailingPercents) { item in
                        let v = item.value
                        let sign = v >= 0 ? "+" : ""
                        let color: Color = v >= 0 ? .green : .red
                        HStack(spacing: 4) {
                            Text(item.label).foregroundColor(.secondary)
                            Text("\(sign)\(abs(v).formatted(.percent.precision(.fractionLength(0))))")
                                .foregroundColor(color)
                                .monospacedDigit()
                        }
                        .font(.caption2.weight(.semibold))
                    }
                }
                .padding(.top, 8)
                .padding(.trailing, 8)
            }
        }
    }
}

private struct SectionHeader: View {
    let title: String
    var body: some View {
        HStack {
            Text(title).font(.headline)
            Spacer()
        }
        .padding(.top, 8)
    }
}

private struct LinePlaceholder: View {
    var body: some View {
        GeometryReader { geo in
            Path { path in
                let w = geo.size.width
                let h = geo.size.height
                let points = stride(from: 0.0, through: 1.0, by: 0.1).map { t -> CGPoint in
                    let x = CGFloat(t) * w
                    let y = h * (0.5 + 0.35 * CGFloat(sin(t * .pi * 2)))
                    return CGPoint(x: x, y: y)
                }
                guard let first = points.first else { return }
                path.move(to: first)
                for p in points.dropFirst() { path.addLine(to: p) }
            }
            .stroke(LinearGradient(colors: [.blue, .purple], startPoint: .leading, endPoint: .trailing), lineWidth: 2)
        }
    }
}

struct HomeView_Previews: PreviewProvider {
    static var previews: some View {
        HomeView(onSignOut: {})
    }
}

// MARK: - Data Loading
@MainActor
extension HomeView {
    private func reloadData() async {
        #if DEBUG
        let fmt = DateFormatter(); fmt.dateFormat = "yyyy-MM-dd"; print("[Home] Reload for date=\(fmt.string(from: selectedDate))")
        #endif
        isLoading = true
        loadError = nil
        defer { isLoading = false }
        do {
            guard let uid = userId, let config = selectedConfiguration else {
                await ensureConfigurationAndLoad()
                return
            }
            let configId = config.id
            // Load sequentially to minimize cancellation races in refreshable
            let data = try await DataService.shared.fetchSales(businessDate: selectedDate, userId: userId!.uuidString, configurationId: configId)
            let series = try await DataService.shared.fetchWeeklySeries(endingAt: selectedDate, configurationId: configId, userId: userId!)
            revenue = data.revenue
            orders = data.orders
            topLocations = data.topLocations
            locationCount = data.topLocations.count
            locationNonZeroCount = data.topLocations.filter { $0.orders > 0 }.count
            weeklyAll = series.all
            weeklyByLoc = series.byLocation
            // Hourly distribution (uses guest checks); respect selected location if present
            do {
                let hp = try await TicketService.shared.fetchHourlySales(date: selectedDate, configurationId: configId, locRef: selectedLocCode)
                hourlyPoints = hp
            } catch {
                #if DEBUG
                print("[Home] Hourly fetch failed: \(error.localizedDescription)")
                #endif
                hourlyPoints = (0...23).map { .init(hour: $0, revenue: 0) }
            }
            #if DEBUG
            print("[Home] KPI revenue=\(revenue) orders=\(orders) avg=\(orders > 0 ? revenue/Double(orders) : 0)")
            #endif
        } catch {
            // Treat various cancellation forms without clearing UI
            let nsErr = error as NSError
            let isURLCancelled = (nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled)
            let msg = error.localizedDescription.lowercased()
            if error is CancellationError || isURLCancelled || msg.contains("cancelled") || msg.contains("canceled") {
                #if DEBUG
                print("[Home] Reload cancelled (tolerated) — keeping existing data")
                #endif
                return
            }
            // Se non troviamo dati o c'è un errore, azzeriamo i valori
            revenue = 0
            orders = 0
            topLocations = []
            locationCount = 0
            locationNonZeroCount = 0
            weeklyAll = []
            weeklyByLoc = [:]
            hourlyPoints = (0...23).map { .init(hour: $0, revenue: 0) }
            loadError = error.localizedDescription
            #if DEBUG
            print("[Home] Load error: \(error.localizedDescription)")
            #endif
        }
    }
    
    private func refreshHourlyData() async {
        guard let config = selectedConfiguration else { return }
        do {
            // Refresh both hourly data and weekly series since they read from Supabase
            async let hourlyTask = TicketService.shared.fetchHourlySales(date: selectedDate, configurationId: config.id, locRef: selectedLocCode)
            async let weeklyTask = DataService.shared.fetchWeeklySeries(endingAt: selectedDate, configurationId: config.id, userId: userId!)
            
            let (hp, series) = try await (hourlyTask, weeklyTask)
            hourlyPoints = hp
            weeklyAll = series.all
            weeklyByLoc = series.byLocation
            
            #if DEBUG
            print("[Home] Hourly and weekly data refreshed after DB write completion")
            #endif
        } catch {
            #if DEBUG
            print("[Home] Post-refresh data update failed: \(error.localizedDescription)")
            #endif
            hourlyPoints = (0...23).map { .init(hour: $0, revenue: 0) }
        }
    }
}

// MARK: - Filtering
extension HomeView {
    private var filteredLocations: [TopLocation] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return topLocations }
        let lower = q.lowercased()
        return topLocations.filter { loc in
            loc.name.lowercased().contains(lower) || loc.code.lowercased().contains(lower)
        }
    }

    private var trendPoints: [DailyPoint] {
        if let code = selectedLocCode {
            if let arr = weeklyByLoc[code] { return arr }
            // se non presente, restituiamo serie a zero con stesse date
            return weeklyAll.map { DailyPoint(date: $0.date, revenue: 0) }
        } else {
            return weeklyAll
        }
    }

    private var displayedRevenue: Double {
        if let code = selectedLocCode, let loc = topLocations.first(where: { $0.code == code }) {
            return loc.revenue
        }
        return revenue
    }

    private var displayedOrders: Int {
        if let code = selectedLocCode, let loc = topLocations.first(where: { $0.code == code }) {
            return loc.orders
        }
        return orders
    }

    // MARK: - User Avatar
    private var userAvatarURL: URL? {
        #if canImport(Supabase)
        if let s = metaString("avatar_url"), let url = URL(string: s) { return url }
        if let s = metaString("picture"), let url = URL(string: s) { return url }
        #endif
        return nil
    }
    private var userInitials: String {
        #if canImport(Supabase)
        if let user = SupabaseManager.shared.client.auth.currentUser {
            if let full = metaString("full_name"), let ini = initials(from: full) { return ini }
            if let email = user.email, let namePart = email.split(separator: "@").first { return initials(from: String(namePart)) ?? "" }
        }
        #endif
        return ""
    }
    #if canImport(Supabase)
    private func metaString(_ key: String) -> String? {
        guard let meta = SupabaseManager.shared.client.auth.currentUser?.userMetadata, let v = meta[key] else { return nil }
        // Supabase AnyJSON may expose different numeric cases depending on version.
        // We only special-case strings; everything else falls back to description.
        if case let .string(s) = v { return s }
        let desc = String(describing: v)
        return desc == "null" ? nil : desc
    }
    #endif
    private func initials(from string: String) -> String? {
        let comps = string
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: CharacterSet.whitespaces)
            .filter { !$0.isEmpty }
        if comps.isEmpty { return nil }
        let first = comps.first?.first
        let last = comps.dropFirst().last?.first
        let chars: [Character] = [first, last].compactMap { $0 }
        if chars.isEmpty { return nil }
        return String(chars).uppercased()
    }

    // MARK: - Persistence helpers
    private static func key(for userId: UUID) -> String { "last_configuration_id_\(userId.uuidString)" }
    private static func saveLastConfigurationId(_ id: String, for userId: UUID) {
        UserDefaults.standard.set(id, forKey: key(for: userId))
    }
    private static func loadLastConfigurationId(for userId: UUID) -> String? {
        UserDefaults.standard.string(forKey: key(for: userId))
    }

}

// MARK: - Trend Card
private struct WeeklyTrendCard: View {
    let points: [DailyPoint]
    @State private var selectedDate: Date? = nil
    var body: some View {
        // Ensure stable order and stable domain to avoid squashed curves
        let sorted = points.sorted { $0.date < $1.date }
        let items = Array(sorted.enumerated()) // (index, DailyPoint)
        let minPoint = sorted.min(by: { $0.revenue < $1.revenue })
        let maxPoint = sorted.max(by: { $0.revenue < $1.revenue })
        let maxVal = max(sorted.map { $0.revenue }.max() ?? 0, 1)
        let yTop = maxVal * 1.18
        Chart {
            ForEach(items, id: \.offset) { i, p in
                LineMark(
                    x: .value("Giorno", i),
                    y: .value("Revenue", p.revenue)
                )
                .interpolationMethod(.monotone)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                .foregroundStyle(Color.accentColor)
            }
            ForEach(items, id: \.offset) { i, p in
                PointMark(
                    x: .value("Giorno", i),
                    y: .value("Revenue", p.revenue)
                )
                .symbolSize(16)
                .foregroundStyle(Color.accentColor.opacity(0.6))
            }
            if let minPoint {
                if let idx = sorted.firstIndex(where: { $0.date == minPoint.date }) {
                PointMark(x: .value("Giorno", idx), y: .value("Revenue", minPoint.revenue))
                    .symbol(.circle)
                    .symbolSize(60)
                    .foregroundStyle(Color.red)
                    .annotation(position: .bottom, alignment: .center) {
                        Text(formatEuroAbbrev(minPoint.revenue)).font(.caption2).foregroundColor(.red)
                    }
                }
            }
            if let maxPoint {
                if let idx = sorted.firstIndex(where: { $0.date == maxPoint.date }) {
                PointMark(x: .value("Giorno", idx), y: .value("Revenue", maxPoint.revenue))
                    .symbol(.circle)
                    .symbolSize(60)
                    .foregroundStyle(Color.green)
                    .annotation(position: .top, alignment: .center) {
                        Text(formatEuroAbbrev(maxPoint.revenue)).font(.caption2).foregroundColor(.green)
                    }
                }
            }
            // Selection indicator (snap to nearest point; no domain shift)
            if let selectedDate, let sel = sorted.min(by: { abs($0.date.timeIntervalSince(selectedDate)) < abs($1.date.timeIntervalSince(selectedDate)) }), let selIdx = sorted.firstIndex(where: { $0.date == sel.date }) {
                PointMark(x: .value("Giorno", selIdx), y: .value("Revenue", sel.revenue))
                    .symbol(.circle)
                    .symbolSize(80)
                    .foregroundStyle(Color.accentColor)
                    .annotation(position: .top, alignment: .center) {
                        let day = shortWeekdayEN(sel.date)
                        let val = formatEuroK1(sel.revenue)
                        VStack(spacing: 2) {
                            Text(day)
                            Text(val)
                        }
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color(UIColor.systemBackground))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.06), radius: 3, x: 0, y: 1)
                    }
            }
        }
        .chartXScale(domain: 0 ... 6)
        .chartYScale(domain: 0...yTop)
        .chartXAxis {
            AxisMarks(values: Array(0...6)) { value in
                AxisGridLine()
                AxisTick()
            }
        }
        .chartYAxis(.hidden)
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle().fill(Color.clear).contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let frame = geo[proxy.plotAreaFrame]
                            let xInPlot = value.location.x - frame.origin.x
                            if let xVal: Double = proxy.value(atX: xInPlot) {
                                let idx = Int((xVal).rounded())
                                if idx >= 0 && idx < sorted.count { selectedDate = sorted[idx].date }
                            }
                        }
                        .onEnded { _ in
                            // Fade selection after a short delay
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { selectedDate = nil }
                        }
                    )
            }
        }
    }
    private func label(for date: Date) -> String {
        let fmt = DateFormatter(); fmt.locale = Locale(identifier: "it_IT"); fmt.dateFormat = "dd MMM"; fmt.timeZone = TimeZone(secondsFromGMT: 0)
        return fmt.string(from: date)
    }

    private func shortWeekday(_ date: Date) -> String {
        let fmt = DateFormatter(); fmt.locale = Locale(identifier: "it_IT"); fmt.dateFormat = "E"; fmt.timeZone = TimeZone(secondsFromGMT: 0)
        return fmt.string(from: date)
    }
    private func shortWeekdayEN(_ date: Date) -> String {
        let fmt = DateFormatter(); fmt.locale = Locale(identifier: "en_US_POSIX"); fmt.dateFormat = "E"; fmt.timeZone = TimeZone(secondsFromGMT: 0)
        let day = fmt.string(from: date).lowercased()
        // Return only first letter to save space
        return String(day.prefix(1))
    }

    private func formatEuroAbbrev(_ value: Double) -> String {
        let absVal = abs(value)
        let sign = value < 0 ? "-" : ""
        if absVal >= 1_000_000 {
            let v = (absVal / 1_000_000).rounded(toPlaces: 1)
            return "\(sign)€\(v)M"
        } else if absVal >= 1_000 {
            let v = (absVal / 1_000).rounded(toPlaces: 1)
            return "\(sign)€\(v)k"
        } else {
            return value.formatted(.currency(code: "EUR").precision(.fractionLength(0)))
        }
    }

    private func formatEuroK1(_ value: Double) -> String {
        let k = (value / 1_000)
        return "€" + k.rounded(toPlaces: 1) + "k"
    }

    private func formatEuroExact(_ value: Double) -> String {
        value.formatted(.currency(code: "EUR").precision(.fractionLength(2)))
    }
}

// MARK: - Hourly Sales Card
private struct HourlySalesCard: View {
    let points: [TicketService.HourlyPoint]
    @State private var selectedHour: Int? = nil
    var body: some View {
        let sorted = points.sorted { $0.hour < $1.hour }
        // Top-2 positive peaks (distinct hours) with separation >= 3h
        let positives = points.filter { $0.revenue > 0 }
            .sorted { $0.revenue > $1.revenue }
        let maxPoint = positives.first
        let secondPoint: TicketService.HourlyPoint? = {
            guard let maxPoint else { return nil }
            let threshold = 3 // hours
            return positives.dropFirst().first { abs($0.hour - maxPoint.hour) >= threshold }
        }()
        let maxVal = max(sorted.map { $0.revenue }.max() ?? 0, 1)
        let yTop = maxVal * 1.18
        Chart {
            ForEach(sorted, id: \.hour) { p in
                LineMark(
                    x: .value("Ora", p.hour),
                    y: .value("Revenue", p.revenue)
                )
                .interpolationMethod(.monotone)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                .foregroundStyle(Color.accentColor)
            }
            ForEach(sorted, id: \.hour) { p in
                PointMark(
                    x: .value("Ora", p.hour),
                    y: .value("Revenue", p.revenue)
                )
                .symbolSize(16)
                .foregroundStyle(Color.accentColor.opacity(0.6))
            }
            if let maxPoint, maxPoint.revenue > 0 {
                PointMark(
                    x: .value("Ora", maxPoint.hour),
                    y: .value("Revenue", maxPoint.revenue)
                )
                .symbol(.circle)
                .symbolSize(60)
                .foregroundStyle(Color.green)
                .annotation(position: .top, alignment: .center) {
                    Text(maxPoint.revenue.formatted(.currency(code: "EUR").precision(.fractionLength(0))))
                        .font(.caption2)
                        .foregroundColor(.green)
                }
            }
            if let secondPoint {
                PointMark(
                    x: .value("Ora", secondPoint.hour),
                    y: .value("Revenue", secondPoint.revenue)
                )
                .symbol(.circle)
                .symbolSize(50)
                .foregroundStyle(Color.green.opacity(0.85))
                .annotation(position: .top, alignment: .center) {
                    Text(secondPoint.revenue.formatted(.currency(code: "EUR").precision(.fractionLength(0))))
                        .font(.caption2)
                        .foregroundColor(.green)
                }
            }
            if let selectedHour,
               let sel = sorted.first(where: { $0.hour == selectedHour }) {
                PointMark(x: .value("Ora", sel.hour), y: .value("Revenue", sel.revenue))
                    .symbol(.circle)
                    .symbolSize(80)
                    .foregroundStyle(Color.accentColor)
                    .annotation(position: .top, alignment: .center) {
                        VStack(spacing: 2) {
                            Text(String(format: "%02d:00", sel.hour))
                            Text(sel.revenue.formatted(.currency(code: "EUR").precision(.fractionLength(0))))
                        }
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color(UIColor.systemBackground))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.06), radius: 3, x: 0, y: 1)
                    }
            }
        }
        .chartXScale(domain: (-0.5)...(23.5))
        .chartYScale(domain: 0...yTop)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle().fill(Color.clear).contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let frame = geo[proxy.plotAreaFrame]
                            let xInPlot = value.location.x - frame.origin.x
                            if let xVal: Double = proxy.value(atX: xInPlot) {
                                let h = Int((xVal).rounded())
                                if (0...23).contains(h) { selectedHour = h }
                            }
                        }
                        .onEnded { _ in
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { selectedHour = nil }
                        }
                    )
            }
        }
        // No background or card container: keep transparent like weekly trend
    }
}

// MARK: - Avatar View
private struct UserAvatarView: View {
    let url: URL?
    var initials: String = ""
    var body: some View {
        ZStack {
            if let url {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image): image.resizable().scaledToFill()
                    case .failure(_): fallbackInitials
                    case .empty: ProgressView().scaleEffect(0.6)
                    @unknown default: fallbackInitials
                    }
                }
            } else {
                fallbackInitials
            }
        }
        .frame(width: 28, height: 28)
        .clipShape(Circle())
        .overlay(Circle().stroke(Color.primary.opacity(0.06), lineWidth: 1))
    }
    private var fallbackInitials: some View {
        let bg = Color.gray.opacity(0.2)
        return Text(initials)
            .font(.caption2.weight(.bold))
            .foregroundColor(.primary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(bg)
    }
}

private extension Double {
    func rounded(toPlaces places: Int) -> String {
        let divisor = pow(10.0, Double(places))
        let rounded = (self * divisor).rounded() / divisor
        return String(format: "%.\(places)f", rounded)
    }
}

// MARK: - Config & Data Flow
@MainActor
extension HomeView {
    // MARK: - Manual Refresh (GuestChecks v4 -> Supabase -> reload)
    private func manualRefresh() async {
        guard let uid = userId, let config = selectedConfiguration else { return }
        isRefreshing = true
        isPreloading = true
        isWritingDB = false
        refreshDone = 0
        refreshTotal = 0
        liveByLoc = [:]
        uiUpdatedEarly = false
        loadError = nil
        defer { isRefreshing = false; isPreloading = false; isWritingDB = false; uiUpdatedEarly = false }
        do {
            try await RefreshService.shared.refresh(
                date: selectedDate,
                userId: uid,
                configurationId: config.id
            ) { done, total, progress in
                // Handle processing phases
                if let p = progress {
                    if p.locRef == "__PROCESSING__" {
                        isPreloading = false
                        // Show processing message
                        dbChunkLabel = p.name
                        return
                    } else if p.locRef == "__LOADING_CACHE__" {
                        // Show cache loading message
                        dbChunkLabel = p.name
                        return
                    } else if p.locRef == "__MERGING__" {
                        // Show merging message
                        dbChunkLabel = p.name
                        return
                    } else if p.locRef == "__FINALIZING__" {
                        // Show finalizing message
                        dbChunkLabel = p.name
                        return
                    } else if p.locRef == "__UI_UPDATE__" {
                        uiUpdatedEarly = true
                        liveByLoc = [:] // Clear to prepare for new complete data
                        dbChunkLabel = nil // Clear processing messages
                        return
                    } else if p.locRef.hasPrefix("__DB_WRITE") {
                        isWritingDB = true
                        isPreloading = false
                        // Show human-friendly chunk progress label (stored in LocationProgress.name)
                        dbChunkLabel = p.name.isEmpty ? nil : p.name
                        refreshDone = done
                        refreshTotal = total
                        return
                    }
                }
                
                refreshDone = done
                refreshTotal = total
                if done > 0 || progress != nil { isPreloading = false }
                
                // Handle individual location data updates
                if let p = progress, !p.locRef.hasPrefix("__DB_WRITE") && !p.locRef.hasPrefix("__UI_UPDATE") {
                    liveByLoc[p.locRef] = (name: p.name, revenue: p.sales, orders: p.tickets)
                    
                    // Update visible KPIs with complete data (only if we're in early update phase)
                    if uiUpdatedEarly {
                        let totals = liveByLoc.values.reduce((rev: 0.0, ord: 0)) { acc, v in (acc.rev + v.revenue, acc.ord + v.orders) }
                        revenue = totals.rev
                        orders = totals.ord
                        locationCount = liveByLoc.count
                        locationNonZeroCount = liveByLoc.values.filter { $0.orders > 0 }.count
                        topLocations = liveByLoc.map { (code, v) in TopLocation(code: code, name: v.name, revenue: v.revenue, orders: v.orders) }
                            .sorted(by: { $0.revenue > $1.revenue })
                    }
                }
            }
            // Only reload data from Supabase if we didn't update UI early
            if !uiUpdatedEarly {
                await reloadData()
            } else {
                // If we updated UI early, we still need to refresh hourly data from Supabase
                // since it wasn't included in the early update
                await refreshHourlyData()
            }
        } catch {
            loadError = error.localizedDescription
        }
        // Clear transient memory to avoid lingering local cache
        liveByLoc.removeAll(keepingCapacity: false)
    }


    private func ensureConfigurationAndLoad() async {
        if userId == nil {
            #if canImport(Supabase)
            do {
                let uid = try await ConfigurationService.shared.getCurrentUserId()
                userId = uid
                loadDeviceMemoryFlag() // Carica il flag dopo aver ottenuto l'userId
            } catch {
                // Fallback for simulator/dev flows without real auth
                #if targetEnvironment(simulator)
                // Use fixed dev user + configuration for simulator-only mock
                userId = UUID(uuidString: "7abe917e-2716-46d8-aeae-98398097a70d")
                loadDeviceMemoryFlag() // Carica il flag anche per il simulatore
                // Use previous dev config as fallback to keep simulator UX working
                let mockCfg = BiapiConfiguration(
                    id: "9f79dccf-a6b2-4ce3-b4b4-74c7cc309f44",
                    configuration_name: "Dev Config (Sim)",
                    base_url: "-",
                    org_identifier: "-",
                    user_id: nil,
                    is_active: nil
                )
                selectedConfiguration = mockCfg
                await reloadData()
                return
                #else
                loadError = error.localizedDescription
                return
                #endif
            }
            #else
            loadError = "SDK Supabase non presente nel target"
            return
            #endif
        }

        if selectedConfiguration == nil {
            do {
                isLoadingConfigs = true
                let configs = try await ConfigurationService.shared.fetchConfigurations(forUserId: userId!)
                configurations = configs
                isLoadingConfigs = false
                if configs.isEmpty {
                    noConfigs = true
                    return
                } else if configs.count == 1 {
                    noConfigs = false
                    selectedConfiguration = configs.first
                } else {
                    noConfigs = false
                    // Se esiste una scelta precedente, riusa automaticamente
                    if let persisted = Self.loadLastConfigurationId(for: userId!), let match = configs.first(where: { $0.id == persisted }) {
                        selectedConfiguration = match
                    } else {
                        // Present after state applied to avoid empty sheet initially
                        DispatchQueue.main.async { showConfigPicker = true }
                        return
                    }
                }
            } catch {
                isLoadingConfigs = false
                loadError = error.localizedDescription
                return
            }
        }

        await reloadData()
    }

    private func presentConfigurationPicker() async {
        guard let uid = userId else { return }
        isLoadingConfigs = true
        showConfigPicker = true
        do {
            let configs = try await ConfigurationService.shared.fetchConfigurations(forUserId: uid)
            configurations = configs
            noConfigs = configs.isEmpty
        } catch {
            loadError = error.localizedDescription
        }
        // Fallback in simulatore: se non arrivano config, mostra almeno la dev config sim
        #if targetEnvironment(simulator)
        if configurations.isEmpty {
            configurations = [
                BiapiConfiguration(
                    id: "9f79dccf-a6b2-4ce3-b4b4-74c7cc309f44",
                    configuration_name: "Dev Config (Sim)",
                    base_url: "-",
                    org_identifier: "-",
                    user_id: nil,
                    is_active: nil
                )
            ]
            noConfigs = false
        }
        #endif
        isLoadingConfigs = false
    }
}

// MARK: - Configuration Picker Sheet
extension HomeView {
    @ViewBuilder
    fileprivate var configurationPicker: some View {
        NavigationStack {
            Group {
                if isLoadingConfigs {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("Caricamento configurazioni…").font(.footnote).foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        Section("Seleziona configurazione") {
                            ForEach(configurations) { cfg in
                                Button {
                                    selectedConfiguration = cfg
                                    showConfigPicker = false
                                    if let uid = userId { Self.saveLastConfigurationId(cfg.id, for: uid) }
                                    Task { await reloadData() }
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(cfg.configuration_name).font(.body.weight(.semibold))
                                            HStack(spacing: 8) {
                                                Text(cfg.org_identifier).font(.caption2).foregroundColor(.secondary).textCase(.uppercase).monospaced()
                                                Text(cfg.base_url).font(.caption2).foregroundColor(.secondary)
                                            }
                                        }
                                        Spacer()
                                        if cfg.id == selectedConfiguration?.id {
                                            Image(systemName: "checkmark").foregroundColor(.accentColor)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Configurazioni")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annulla") { showConfigPicker = false }
                }
            }
        }
    }
    
    // MARK: - Device Memory Flag Management
    
    private func loadDeviceMemoryFlag() {
        guard let userId = userId else { return }
        useDeviceMemoryOnly = DeviceMemoryManager.isDeviceMemoryOnlyEnabled(for: userId)
    }
    
    private func toggleDeviceMemoryFlag() {
        guard let userId = userId else { return }
        useDeviceMemoryOnly.toggle()
        DeviceMemoryManager.setDeviceMemoryOnly(useDeviceMemoryOnly, for: userId)
        
        // Mostra un feedback visivo
        let message = useDeviceMemoryOnly ? "Modalità memoria device attivata" : "Modalità Supabase attivata"
        print("🔧 [UI] \(message)")
    }
}
