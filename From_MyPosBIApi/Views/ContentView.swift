import SwiftUI
import Supabase

struct ContentView: View {
    @StateObject private var authManager = AuthManager()
    @StateObject private var configurationService = BIAPIConfigurationService()
    @StateObject private var userProfileService = UserProfileService(supabase: SupabaseConfig.createClient())
    @StateObject private var orderTypeService = OrderTypeService(supabase: SupabaseConfig.createClient())
    @StateObject private var orderTypeMappingService = OrderTypeMappingService(supabase: SupabaseConfig.createClient())
    
    // Shared state for onboarding visibility
    @State private var isOnboardingActive = false
    
    // Splash screen state
    @State private var showSplash = true
    @State private var logoScale: CGFloat = 0.8
    @State private var logoOpacity: Double = 0.0
    @State private var initializationProgress: Double = 0.0
    @State private var currentTask = "Starting app..."
    
    var body: some View {
        Group {
            if showSplash {
                splashScreen
            } else if authManager.isAuthenticated {
                TabView {
                    // Tab Home
                    HomePageView(
                        authManager: authManager,
                        configurationService: configurationService,
                        userProfileService: userProfileService,
                        orderTypeMappingService: orderTypeMappingService,
                        isOnboardingActive: $isOnboardingActive
                    )
                    .tabItem {
                        Image(systemName: "house")
                        Text("Home")
                    }
                    
                    // Tab Brand Tokens (ora naviga verso BIAPI)
                    BIAPIManagementView(
                        authManager: authManager,
                        supabase: userProfileService.supabaseClient,
                        configurationService: configurationService,
                        userProfileService: userProfileService,
                        orderTypeService: orderTypeService,
                        orderTypeMappingService: orderTypeMappingService
                    )
                    .tabItem {
                        Image(systemName: "gear")
                        Text("Settings")
                    }
                    
                    // Tab Cache Management
                    NavigationView {
                        CacheManagementView(
                            ticketService: TicketDataService(tokenService: BIAPITokenService()),
                            configurationService: configurationService
                        )
                    }
                    .tabItem {
                        Image(systemName: "externaldrive")
                        Text("Cache")
                    }
                }
                .opacity(isOnboardingActive ? 0 : 1)
                .animation(.easeInOut(duration: 0.3), value: isOnboardingActive)
            } else {
                LoginView()
                    .environmentObject(authManager)
            }
        }
        .task {
            await initializeApp()
        }
    }
    
    // MARK: - Splash Screen (matching SplashScreenView design)
    private var splashScreen: some View {
        ZStack {
            // Sfondo scuro
            Color(red: 10/255, green: 10/255, blue: 26/255)
                .ignoresSafeArea()
            
            VStack(spacing: 0) {
                Spacer()
                
                // Icona centrale semplificata
                ZStack {
                    Circle()
                        .stroke(Color.cyan.opacity(0.7), lineWidth: 2)
                        .frame(width: 180, height: 180)
                        .shadow(color: Color.cyan.opacity(0.5), radius: 10)
                    
                    Image(systemName: "network")
                        .font(.system(size: 60, weight: .light))
                        .foregroundColor(.white)
                        .scaleEffect(logoScale)
                        .opacity(logoOpacity)
                }
                
                // Nome app
                Text("MyPosBIApi")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.top, 25)
                    .opacity(logoOpacity)
                
                // Sottotitolo
                Text("Data-Driven Decisions")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundColor(Color(red: 187/255, green: 187/255, blue: 187/255))
                    .padding(.top, 8)
                    .opacity(logoOpacity)
                
                Spacer()
                
                // Progress section
                VStack(spacing: 10) {
                    // Custom progress bar
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color(red: 51/255, green: 51/255, blue: 51/255))
                            .frame(width: 200, height: 4)
                        
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color.cyan)
                            .frame(width: 200 * initializationProgress, height: 4)
                            .animation(.easeInOut(duration: 0.3), value: initializationProgress)
                    }
                    
                    Text(currentTask)
                        .font(.system(size: 14, weight: .regular))
                        .foregroundColor(Color(red: 170/255, green: 170/255, blue: 170/255))
                }
                .padding(.horizontal, 40)
                .padding(.bottom, 60)
                .opacity(logoOpacity)
                
                Spacer()
            }
        }
        .onAppear {
            // Animazione logo entrance
            withAnimation(.easeOut(duration: 0.8)) {
                logoScale = 1.0
                logoOpacity = 1.0
            }
        }
    }
    
    // MARK: - Initialization
    private func initializeApp() async {
        let startTime = Date()
        
        // Initialize with progress simulation
        await simulateInitialization()
        
        // Initialize auth manager
        await authManager.initialize()
        
        // Set active service references
        authManager.setActiveServices(
            configurationService: configurationService,
            orderTypeService: orderTypeService,
            orderTypeMappingService: orderTypeMappingService
        )
        
        // Ensure minimum splash time
        let elapsedTime = Date().timeIntervalSince(startTime)
        let minimumTime: TimeInterval = 1.5
        
        if elapsedTime < minimumTime {
            let remainingTime = minimumTime - elapsedTime
            try? await Task.sleep(nanoseconds: UInt64(remainingTime * 1_000_000_000))
        }
        
        // Hide splash screen
        await MainActor.run {
            withAnimation(.easeInOut(duration: 0.5)) {
                showSplash = false
            }
        }
    }
    
    private func simulateInitialization() async {
        let steps = [
            ("Starting services...", 0.2),
            ("Configuring authentication...", 0.4),
            ("Loading preferences...", 0.6),
            ("Initializing network...", 0.8),
            ("Ready!", 1.0)
        ]
        
        for (task, progress) in steps {
            await MainActor.run {
                currentTask = task
                withAnimation(.easeInOut(duration: 0.3)) {
                    initializationProgress = progress
                }
            }
            try? await Task.sleep(nanoseconds: 200_000_000) // 0.2s
        }
    }
}
