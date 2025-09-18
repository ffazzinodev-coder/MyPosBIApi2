import SwiftUI
import Foundation

struct ReceiptDetailView: View {
    let ticket: TicketDetail
    let location: DailySalesCacheByLocRef
    let selectedDate: Date
    let configuration: BIAPIConfiguration
    let onDismiss: () -> Void
    
    @StateObject private var ticketService: TicketDataService
    @State private var journalLogData: JournalLogResponse?
    @State private var isLoading = true
    @State private var error: String?
    @State private var dragOffset: CGFloat = 0
    @State private var isAnimating = false
    
    init(ticket: TicketDetail, location: DailySalesCacheByLocRef, selectedDate: Date, configuration: BIAPIConfiguration, tokenService: BIAPITokenService, onDismiss: @escaping () -> Void) {
        self.ticket = ticket
        self.location = location
        self.selectedDate = selectedDate
        self.configuration = configuration
        self.onDismiss = onDismiss
        
        self._ticketService = StateObject(wrappedValue: TicketDataService(tokenService: tokenService))
    }
    
    // Gesture thresholds for swipe back
    private let swipeThreshold: CGFloat = 100
    private let velocityThreshold: CGFloat = 500
    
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
                        // Header
                        ReceiptDetailHeader(
                            ticketNumber: ticket.chkNum,
                            locationName: location.extractedLocationName,
                            selectedDate: selectedDate,
                            onBack: handleDismiss,
                            onRefresh: loadReceiptData
                        )
                        
                        // Main content
                        if isLoading {
                            LoadingReceiptView()
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else if let error = error {
                            ErrorReceiptView(message: error, onRetry: loadReceiptData)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else if let journalData = journalLogData {
                            JSONDisplayView(jsonResponse: journalData)
                        } else {
                            EmptyReceiptView()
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
        .onAppear {
            loadReceiptData()
        }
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
    
    private func loadReceiptData() {
        isLoading = true
        error = nil
        
        Task {
            guard let configuration = await getConfigurationForLocation() else {
                await MainActor.run {
                    error = "Configurazione non trovata"
                    isLoading = false
                }
                return
            }
            
            let result = await ticketService.fetchJournalLogDetails(
                configuration: configuration,
                locRef: location.extractedLocRef,
                busDt: selectedDate,
                guestCheckId: ticket.id  // Use the real guestCheckId
            )
            
            await MainActor.run {
                switch result {
                case .success(let journalData):
                    journalLogData = journalData
                    isLoading = false
                    
                case .failure(let error):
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
}

// MARK: - Header Component

struct ReceiptDetailHeader: View {
    let ticketNumber: Int
    let locationName: String
    let selectedDate: Date
    let onBack: () -> Void
    let onRefresh: () -> Void
    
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
                
                Button(action: onRefresh) {
                    Image(systemName: "arrow.clockwise.circle")
                        .font(.system(size: DesignSystem.Layout.smallIconSize))
                        .foregroundColor(.green)
                }
                .buttonStyle(.plain)
            }
            .standardPadding()
            
            // Receipt title - Compact version
            VStack(spacing: 2) {
                Text("Receipt #\(ticketNumber)")
                    .font(DesignSystem.Typography.headlineLarge)
                    .foregroundColor(.primary)
                
                Text("\(locationName)")
                    .font(DesignSystem.Typography.labelMedium)
                    .foregroundColor(.secondary)
                
                Text(formattedDate)
                    .font(DesignSystem.Typography.labelSmall)
                    .foregroundColor(.blue)
            }
            .padding(.horizontal, DesignSystem.Spacing.md)
            .padding(.vertical, DesignSystem.Spacing.sm)
            
            // Divider
            Rectangle()
                .fill(Color(.systemGray5))
                .frame(height: 0.5)
                .opacity(0.6)
        }
        .background(Color(.systemBackground))
    }
}

// MARK: - Receipt Display Component

struct JSONDisplayView: View {
    let jsonResponse: JournalLogResponse
    @State private var showRawJSON = false
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignSystem.Spacing.md) {
                // Header with toggle
                HStack {
                    Text("Receipt Details")
                        .font(DesignSystem.Typography.headlineLarge)
                        .foregroundColor(.primary)
                    
                    Spacer()
                    
                    Button(showRawJSON ? "Scontrino" : "JSON") {
                        withAnimation(.smooth(duration: 0.3)) {
                            showRawJSON.toggle()
                        }
                    }
                    .font(DesignSystem.Typography.labelMedium)
                    .foregroundColor(.blue)
                    .padding(.horizontal, DesignSystem.Spacing.sm)
                    .padding(.vertical, DesignSystem.Spacing.xs)
                    .background(Color.blue.opacity(0.1))
                    .cornerRadius(DesignSystem.CornerRadius.small)
                }
                .padding(.horizontal, DesignSystem.Spacing.md)
                .padding(.vertical, DesignSystem.Spacing.sm)
                
                if showRawJSON {
                    // Raw JSON Content
                    VStack(alignment: .leading, spacing: 0) {
                        Text(jsonResponse.prettyJSON)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundColor(.primary)
                            .textSelection(.enabled)
                            .padding(DesignSystem.Spacing.md)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(.systemGray6))
                            .cornerRadius(DesignSystem.CornerRadius.medium)
                    }
                    .standardPadding()
                } else {
                    // Journal Text Receipt
                    if jsonResponse.journalTexts.isEmpty {
                        EmptyReceiptView()
                            .padding(.horizontal, DesignSystem.Spacing.sm)
                    } else {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(jsonResponse.journalTexts.enumerated()), id: \.offset) { index, journalText in
                                Text(journalText)
                                    .font(.system(.callout, design: .monospaced))
                                    .foregroundColor(.primary)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                
                                if index < jsonResponse.journalTexts.count - 1 {
                                    Divider()
                                        .padding(.vertical, 2)
                                }
                            }
                        }
                        .padding(.horizontal, DesignSystem.Spacing.sm)
                        .padding(.vertical, DesignSystem.Spacing.md)
                        .background(Color(.systemGray6))
                        .cornerRadius(DesignSystem.CornerRadius.medium)
                        .padding(.horizontal, DesignSystem.Spacing.xs)
                    }
                }
            }
        }
    }
}

// MARK: - Empty Receipt View

struct EmptyReceiptView: View {
    var body: some View {
        VStack(spacing: DesignSystem.Spacing.lg) {
            Image(systemName: "receipt")
                .font(.system(size: 40))
                .foregroundColor(.secondary)
            
            Text("Nessuno Scontrino")
                .font(DesignSystem.Typography.headlineLarge)
                .foregroundColor(.primary)
            
            Text("Non sono stati trovati dati dello scontrino per questo ticket")
                .font(DesignSystem.Typography.bodyMedium)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(DesignSystem.Spacing.xl)
    }
}


// MARK: - Loading, Error, and Empty States

struct LoadingReceiptView: View {
    var body: some View {
        VStack(spacing: DesignSystem.Spacing.lg) {
            ProgressView()
                .scaleEffect(1.2)
                .tint(.accentColor)
            
            Text("Caricamento dettagli scontrino...")
                .font(DesignSystem.Typography.bodyMedium)
                .foregroundColor(.secondary)
        }
    }
}

struct ErrorReceiptView: View {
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


